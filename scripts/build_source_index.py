#!/usr/bin/env python3
"""Build flutter_ui/assets/ebooks/source_index.json: for each knowledgebase topic
(keyed by real KB slug), the passages in each bundled public-domain EPUB that say
the most about it. Run once after the EPUBs or the topic table change:

    python3 scripts/build_source_index.py          # writes the asset
    python3 scripts/build_source_index.py --check  # fails if the asset is stale

Addressing (must match flutter_ui/lib/services/source_index.dart):
  * section   = index into the EPUB's OEBPS/chap_NNN.xhtml files, sorted by name
                (that is the spine order; the title page is not a section).
  * paragraph = index of the non-empty <h1>/<h2>/<h3>/<p>/<dt>/<dd>/<li> block in
                that section, after stripping inner tags, decoding entities and
                collapsing whitespace.
  * passage   = what the reader calls a "page": up to PASSAGE_PARAS consecutive
                paragraphs of one section, starting at the hit paragraph and capped
                at about PASSAGE_WORDS words. OCR splits sentences across <p>s, so
                one paragraph alone is often half a thought.

Ranking: term occurrences in the passage, plus a bonus when a heading-like line in
it names the topic ("OF SATURN"), when a paragraph opens with the term (a topic
sentence), and when the enclosing chapter heading names it; then scaled by focus
(how much of the passage's sibling-topic talk is about this topic, so a list of
fixed stars "like Saturn and Mars" doesn't beat Ptolemy's Saturn paragraph).
Overlapping passages are deduped greedily; the top MAX_HITS per book are kept.

Output is deterministic (sorted keys, stable tie-breaks, no timestamps).
"""
from __future__ import annotations

import json
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EBOOKS = ROOT / "flutter_ui" / "assets" / "ebooks"
OUT = EBOOKS / "source_index.json"
KNOWLEDGE_RS = ROOT / "crates" / "parabola-store" / "src" / "knowledge.rs"
ZODIAC_RS = ROOT / "crates" / "parabola-store" / "src" / "knowledge_zodiac.rs"
NAKSHATRAS_RS = ROOT / "crates" / "parabola-astro" / "src" / "vedic" / "nakshatras.rs"

PASSAGE_PARAS = 3
PASSAGE_WORDS = 220
MAX_HITS = 10
SNIPPET = 90
DEBUG = ""  # set to a slug fragment to print candidate scores to stderr

# ── topics ──────────────────────────────────────────────────────────────────
# slug -> (group, [terms]). A term is a regex fragment matched on word boundaries;
# a leading "=" makes it case-sensitive (Sanskrit names, "Leo"/"Cancer"/"Libra" so
# names, the disease and the pound don't count). Apostrophes match ' and ’.
P = "kb://bodies/"
TOPICS: dict[str, tuple[str, list[str]]] = {
    P + "sun": ("planet", [r"suns?", "=Sol", "=Surya", "=Ravi", "=Arka"]),
    P + "moon": ("planet", [r"moons?", "=Luna", "=Chandra", "=Soma"]),
    P + "mercury": ("planet", ["mercury", "=Budha", "=Hermes"]),
    P + "venus": ("planet", ["venus", "=Sukra", "=Shukra"]),
    P + "mars": ("planet", ["mars", "=Kuja", "=Mangala", "=Angaraka", "=Bhauma"]),
    P + "jupiter": ("planet", ["jupiter", "=Jove", "=Guru", "=Brihaspati", "=Vrihaspati"]),
    P + "saturn": ("planet", [r"saturne?", "=Sani", "=Shani", "=Manda", "=Sauri"]),
    P + "uranus": ("planet", ["uranus", "=Herschel"]),
    P + "neptune": ("planet", ["neptune"]),
    P + "pluto": ("planet", ["pluto"]),
    P + "lunar-nodes": ("planet", ["=Rahu", "=Ketu", r"dragon's\s+(?:head|tail)", r"caput\s+draconis",
                                   r"cauda\s+draconis", r"(?:north|south|moon's)\s+nodes?", r"lunar\s+nodes?"]),
    # signs
    "kb://signs/aries": ("sign", ["=Aries", "=Mesha", "=Mesa"]),
    "kb://signs/taurus": ("sign", ["=Taurus", "=Vrishabha", "=Vrisha", "=Vrishabha"]),
    "kb://signs/gemini": ("sign", ["=Gemini", "=Mithuna"]),
    "kb://signs/cancer": ("sign", ["=Cancer", "=Karka", "=Karkata", "=Kataka", "=Karkataka"]),
    "kb://signs/leo": ("sign", ["=Leo", "=Simha", "=Sinha"]),
    "kb://signs/virgo": ("sign", ["=Virgo", "=Kanya"]),
    "kb://signs/libra": ("sign", ["=Libra", "=Tula", "=Thula"]),
    "kb://signs/scorpio": ("sign", ["=Scorpio", "=Scorpius", "=Vrischika", "=Vrishchika", "=Vrischica"]),
    "kb://signs/sagittarius": ("sign", ["=Sagittarius", "=Sagittary", "=Dhanus", "=Dhanu"]),
    "kb://signs/capricorn": ("sign", ["=Capricorn", "=Capricornus", "=Makara"]),
    "kb://signs/aquarius": ("sign", ["=Aquarius", "=Kumbha"]),
    "kb://signs/pisces": ("sign", ["=Pisces", "=Meena", "=Mina"]),
    # aspects
    "kb://aspects/conjunction": ("aspect", [r"conjunctions?"]),
    "kb://aspects/opposition": ("aspect", [r"oppositions?"]),
    "kb://aspects/trine": ("aspect", [r"trines?", r"trigons?"]),
    "kb://aspects/square": ("aspect", [r"square(?!\s+(?:root|feet|foot|inch|inches|miles|yards|of\s+the))", r"quartiles?"]),
    "kb://aspects/sextile": ("aspect", [r"sextiles?"]),
    "kb://aspects/quincunx": ("aspect", [r"quincunx", r"inconjunct"]),
    # timing, techniques, concepts
    "kb://traditions/essential-dignities-receptions": ("concept", [
        r"exaltations?", r"exalted", r"detriments?", r"triplicit(?:y|ies)", r"dignit(?:y|ies)",
        r"debilit(?:y|ies)", r"receptions?", "=Uchcha", "=Neecha", "=Nicha", r"moolatrikona", r"mulatrikona"]),
    "kb://traditions/decans-faces": ("concept", [r"decans?", r"decanates?", "=Drekkana", "=Drekana", "=Dreshkana"]),
    "kb://traditions/sect-hairesis": ("concept", [
        r"sect(?!\.)", r"hayz", r"hairesis",
        r"(?:diurnal|nocturnal)(?=\s+(?:and\s+(?:diurnal|nocturnal)|planets?|signs?|nativit|births?|figures?|charts?))"]),
    "kb://traditions/annual-profections": ("concept", [r"profections?", r"profectional"]),
    "kb://traditions/firdaria-time-lords": ("concept", [r"firdari(?:a|as)", r"alfridari(?:a|es)", r"fridaria"]),
    "kb://traditions/zodiacal-releasing": ("concept", [r"part\s+of\s+fortune", r"pars\s+fortunae", r"lot\s+of\s+fortune",
                                                       r"zodiacal\s+releasing"]),
    "kb://traditions/dasha-systems": ("concept", [r"dasas?", r"dashas?", r"antardasas?", r"bhuktis?"]),
    "kb://traditions/vimshottari-dasha": ("concept", [r"vimshottari", r"vimsottari", r"vimsottari"]),
    "kb://traditions/nakshatras-lunar-mansions": ("concept", [r"nakshatras?", r"nakshatram", r"lunar\s+mansions?",
                                                               r"asterisms?", r"manazil", r"manzil"]),
    "kb://traditions/ayanamsa-sidereal-zodiac": ("concept", [r"ayanamsa", r"ayanamsha", r"ayanansa",
                                                              r"sidereal\s+zodiac", r"precession\s+of\s+the\s+equinoxes"]),
    "kb://astronomy/equinoxes-solstices-precession": ("concept", [r"precession", r"equinox(?:es)?", r"solstices?",
                                                                   r"equinoctial"]),
    "kb://astronomy/retrograde-and-synodic-cycles": ("concept", [r"retrograde", r"retrogradation", r"stationary",
                                                                  r"synodic"]),
    "kb://astronomy/fixed-stars-and-proper-motion": ("concept", [
        r"fixed\s+stars?", "=Regulus", "=Aldebaran", "=Antares", "=Fomalhaut", "=Spica", "=Algol", "=Sirius",
        "=Arcturus", "=Vega", "=Pleiades", "=Capella", "=Procyon", "=Pollux", "=Castor", "=Canopus", "=Betelgeuze",
        "=Betelgeuse", "=Rigel", "=Altair", "=Deneb", r"proper\s+motions?"]),
    "kb://astronomy/galactic-center": ("concept", [r"milky\s+way", r"galaxy", r"galactic"]),
    "kb://astronomy/ecliptic-declination-out-of-bounds": ("concept", [r"declinations?", r"obliquity"]),
    "kb://astronomy/perigee-apogee-apsides": ("concept", [r"perigee", r"apogee", r"apsides", r"aphelion",
                                                           r"perihelion", r"line\s+of\s+apsides"]),
    "kb://lunations/eclipses": ("concept", [r"eclipses?", r"eclipsed"]),
    "kb://lunations/new-moon": ("concept", [r"new\s+moons?", "=Amavasya", r"change\s+of\s+the\s+moon"]),
    "kb://lunations/full-moon": ("concept", [r"full\s+moons?", "=Purnima"]),
    "kb://cycles/great-conjunction": ("concept", [r"great\s+conjunctions?", r"great\s+mutations?"]),
    "kb://transits/solar-return": ("concept", [r"solar\s+(?:return|revolution)s?", r"revolutions?\s+of\s+the\s+year",
                                               r"annual\s+revolutions?"]),
    "kb://traditions/varshaphala-tajika": ("concept", [r"varshaphala", r"tajika", r"tajaka"]),
    "kb://traditions/panchanga-muhurta": ("concept", [r"muhurtas?", r"muhurthas?", r"tithis?", r"panchanga",
                                                      r"panchang", r"planetary\s+hours?"]),
    "kb://traditions/ashtakavarga": ("concept", [r"ashtakavarga", r"ashtaka\s+varga", r"ashtakvarga", r"bindus?"]),
    "kb://traditions/shadbala-and-avasthas": ("concept", [r"shadbala", r"shad\s+bala", r"avasthas?"]),
    "kb://traditions/shodashavarga": ("concept", [r"shodashavarga", r"shodasavarga", r"vargas?", r"navamsas?",
                                                  r"navamsakas?", r"navamshas?", r"dwadasamsas?", r"trimsamsas?",
                                                  r"hora\s+chart"]),
    "kb://traditions/jaimini-sutras": ("concept", ["=Jaimini"]),
    "kb://traditions/karaka-atmakaraka": ("concept", [r"atmakaraka", r"atma\s+karaka"]),
    "kb://traditions/master-of-the-nativity": ("concept", [r"almuten", r"alcocoden", r"alcochoden", r"hyleg",
                                                           r"lord\s+of\s+the\s+geniture", r"master\s+of\s+the\s+nativity",
                                                           r"apheta", r"anareta"]),
    "kb://traditions/antiscia-contra-antiscia": ("concept", [r"antiscia", r"antiscions?", r"contra-antiscia"]),
    "kb://traditions/krishnamurti-paddhati": ("concept", [r"krishnamurti"]),
}

_HOUSE_ORD = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
              "eleventh", "twelfth"]
_HOUSE_NUM = ["1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th", "9th", "10th", "11th", "12th"]
_HOUSE_EXTRA = {
    1: [r"ascendant", "=Lagna", r"horoscopus", r"horoskopos"],
    4: [r"imum\s+c(?:a|œ|oe)li", r"nadir"],
    7: [r"descendant"],
    10: [r"mid-?heaven", r"medium\s+c(?:a|œ|oe)li"],
}
for _i in range(12):
    TOPICS[f"kb://houses/{_i + 1}"] = ("house", [rf"{_HOUSE_ORD[_i]}\s+house", rf"{_HOUSE_NUM[_i]}\s+house",
                                               rf"house\s+{_i + 1}\b"] + _HOUSE_EXTRA.get(_i + 1, []))

_NAK = {
    "ashwini": ["Ashwini", "Asvini", "Aswini", "Ashvini"], "bharani": ["Bharani"],
    "krittika": ["Krittika", "Krttika", "Kritika", "Krittikas"], "rohini": ["Rohini"],
    "mrigashira": ["Mrigashira", "Mrigasiras", "Mrigasirsha", "Mrgasiras", "Mrigasira"], "ardra": ["Ardra", "Arudra"],
    "punarvasu": ["Punarvasu", "Punarvasus"], "pushya": ["Pushya", "Pusya", "Tishya"],
    "ashlesha": ["Ashlesha", "Aslesha", "Asresha", "Aslesha"], "magha": ["Magha", "Makha", "Maghas"],
    "purva-phalguni": [r"Purva[\s-]+Phalguni"], "uttara-phalguni": [r"Uttara[\s-]+Phalguni"],
    "hasta": ["Hasta"], "chitra": ["Chitra", "Citra"], "swati": ["Swati", "Svati"],
    "vishakha": ["Vishakha", "Visakha", "Visakhas"], "anuradha": ["Anuradha", "Anuradhas"],
    "jyeshtha": ["Jyeshtha", "Jyeshta", "Jyestha"], "mula": ["Mula", "Moola"],
    "purva-ashadha": [r"Purva[\s-]+Ashadha", r"Purvashadha", r"Purva[\s-]+Shadha"],
    "uttara-ashadha": [r"Uttara[\s-]+Ashadha", r"Uttarashadha", r"Uttara[\s-]+Shadha"],
    "shravana": ["Shravana", "Sravana"], "dhanishta": ["Dhanishta", "Dhanishtha", "Sravishtha", "Shravishtha"],
    "shatabhisha": ["Shatabhisha", "Satabhisha", "Shatabhishaj", "Satabhishaj"],
    "purva-bhadrapada": [r"Purva[\s-]+Bhadrapada"], "uttara-bhadrapada": [r"Uttara[\s-]+Bhadrapada"],
    "revati": ["Revati"],
}
for _slug, _names in _NAK.items():
    TOPICS[f"kb://nakshatras/{_slug}"] = ("nakshatra", ["=" + n for n in _names])

# ── EPUB → sections of paragraphs (mirror of source_index.dart) ─────────────
_BLOCK = re.compile(r"<(h1|h2|h3|p|dt|dd|li)\b[^>]*>([\s\S]*?)</\1>")
_TAG = re.compile(r"<[^>]+>")
_ENT = re.compile(r"&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos|nbsp);")
_NAMED = {"amp": "&", "lt": "<", "gt": ">", "quot": '"', "apos": "'", "nbsp": " "}
_WS = re.compile(r"\s+")


def _ent(m: re.Match) -> str:
    e = m.group(1)
    if e.startswith("#x"):
        return chr(int(e[2:], 16))
    if e.startswith("#"):
        return chr(int(e[1:]))
    return _NAMED[e]


def epub_sections(path: Path) -> list[list[str]]:
    with zipfile.ZipFile(path) as z:
        names = sorted(n for n in z.namelist() if re.fullmatch(r"OEBPS/chap_\d+\.xhtml", n))
        out = []
        for n in names:
            xhtml = z.read(n).decode("utf-8", "replace")
            paras = []
            for m in _BLOCK.finditer(xhtml):
                t = _WS.sub(" ", _ENT.sub(_ent, _TAG.sub("", m.group(2)))).strip()
                if t:
                    paras.append(t)
            out.append(paras)
        return out


# ── books (metadata from the Rust catalog, the single source of truth) ──────
def library_books() -> list[dict]:
    src = KNOWLEDGE_RS.read_text(encoding="utf-8")
    books = []
    for block in re.findall(r"BookDef \{(.*?)\n    \}", src, re.S):
        f = dict(re.findall(r'\n\s+(\w+): "((?:[^"\\]|\\.)*)"', block))
        if f.get("asset_file", "").endswith(".epub") and (EBOOKS / f["asset_file"]).is_file():
            books.append({"id": f["id"], "file": f["asset_file"], "title": f["title"], "author": f["author"],
                          "year": f["original_year"], "url": f["source_url"]})
    return books


def known_slugs() -> set[str]:
    slugs = set(re.findall(r'slug: "(kb://[^"]+)"', KNOWLEDGE_RS.read_text(encoding="utf-8")))
    zod = ZODIAC_RS.read_text(encoding="utf-8")
    nak = NAKSHATRAS_RS.read_text(encoding="utf-8")
    for s in re.findall(r'slug: "([a-z0-9-]+)"', zod):
        slugs.add(f"kb://signs/{s}")
        if s.isdigit():
            slugs.add(f"kb://houses/{s}")
    for s in re.findall(r'slug: "([a-z-]+)"', nak):
        slugs.add(f"kb://nakshatras/{s}")
    return slugs


# ── matching & ranking ──────────────────────────────────────────────────────
def compile_terms(terms: list[str]) -> re.Pattern:
    cs, ci = [], []
    for t in terms:
        t = t.replace("'", "['’]")
        (cs if t.startswith("=") else ci).append(t.lstrip("="))
    parts = []
    if ci:
        parts.append(r"(?i:\b(?:" + "|".join(ci) + r")\b)")
    if cs:
        parts.append(r"\b(?:" + "|".join(cs) + r")\b")
    return re.compile("|".join(parts))


_HEADING = re.compile(r"^(?:(?:CHAPTER|CHAP\.?|BOOK|ADHYAYA|LECTURE|SECTION|PART)\b"
                      r"|(?:Chapter|Chap\.|Book|Section|Part|Lecture)\s+[IVXLC\d]+\b)")
_LUMINARIES = {P + "sun", P + "moon"}
_SKIP_HEADING = re.compile(r"\b(?:INDEX|CONTENTS)\b", re.I)
# A chapter heading naming the topic's kind ("THE INFLUENCES OF THE PLANETARY ORBS") marks home ground.
_GROUP_WORD = {"planet": r"planet", "sign": r"signs|zodiac", "house": r"houses", "aspect": r"aspects?|configuration",
               "nakshatra": r"asterism|nakshatra|lunar\s+mansion"}


def is_heading(p: str) -> bool:
    """A real chapter/book heading, not an OCR running head ("CHAP. IV. | PTOLEMY'S TETRABIBLOS 13")."""
    if len(p.split()) > 14 or re.search(r"[|\]\[]|^\d|\d\s*\W?$", p):
        return False
    if _HEADING.match(p):
        return True
    return p.isupper() and not re.search(r"\d", p) and len(re.findall(r"[A-Z]{3,}", p)) >= 2


def label_for(book_h: str, chap_h: str) -> str:
    return " · ".join(x for x in (book_h, chap_h) if x)


def index_book(sections: list[list[str]], pats: dict[str, re.Pattern], groups: dict[str, list[str]],
               headings: dict[str, int] | None = None):
    headings = {} if headings is None else headings
    # Walk once: per paragraph, heading context and per-topic counts.
    paras = []  # (s, p, text, words, label, heading_text, is_head)
    book_h = chap_h = ""
    for s, ps in enumerate(sections):
        for p, t in enumerate(ps):
            head = is_heading(t)
            if head:
                if re.match(r"^BOOK\b", t, re.I):
                    book_h, chap_h = t, ""
                else:
                    chap_h = t
            paras.append((s, p, t, len(t.split()), label_for(book_h, chap_h), chap_h, head))
    counts = {slug: [len(pat.findall(x[2])) for x in paras] for slug, pat in pats.items()}
    first_term = {slug: [None] * len(paras) for slug in pats}
    for slug, pat in pats.items():
        c = counts[slug]
        for i, x in enumerate(paras):
            if c[i]:
                m = pat.search(x[2])
                first_term[slug][i] = (m.group(0), m.start())

    opens = {slug: [bool(f and f[1] < 12) for f in first_term[slug]] for slug in pats}
    result = {}
    for slug, pat in pats.items():
        c = counts[slug]
        # The luminaries are the reference frame of every planet passage ("with regard to the Sun").
        sibs = [o for o in groups[TOPICS[slug][0]] if o != slug and (o not in _LUMINARIES or slug in _LUMINARIES)]
        group_word = _GROUP_WORD.get(TOPICS[slug][0])
        cands = []
        for i, x in enumerate(paras):
            if not c[i]:
                continue
            # passage: up to PASSAGE_PARAS paragraphs in the same section, ~PASSAGE_WORDS words
            # stop early at a heading or where another topic of the group takes over
            j, words = i, 0
            while j < len(paras) and j - i < PASSAGE_PARAS and paras[j][0] == x[0] and (j == i or (
                    words < PASSAGE_WORDS and not paras[j][6] and not any(opens[o][j] for o in sibs))):
                words += paras[j][3]
                j += 1
            n = sum(c[i:j])
            if not n:
                continue
            score = float(n)
            score += sum(3.0 for k in range(i, j) if c[k] and paras[k][6])           # heading names topic
            score += sum(3.0 for k in range(i, j) if opens[slug][k] and paras[k][3] >= 8)  # topic sentence
            chap = paras[i][5]
            if chap and _SKIP_HEADING.search(chap):
                continue
            if chap and pat.search(chap):                                             # inside "its" chapter
                score += 2.0
            elif chap and group_word and re.search(group_word, chap, re.I):
                score += 1.5
            sib = sum(counts[o][k] for o in sibs for k in range(i, j))
            score *= n / (n + 0.5 * sib)
            score *= min(1.0, words / 40)  # table cells and index lines are not passages
            term = first_term[slug][i][0]
            cands.append((-round(score, 6), i, j, term))
            if DEBUG and DEBUG in slug:
                print(f"{-round(score, 3)} n={n} sib={sib} {paras[i][0]}.{paras[i][1]}+{j - i} {x[2][:70]!r}", file=sys.stderr)
        cands.sort(key=lambda t: (t[0], t[1]))
        taken: list[tuple[int, int]] = []
        hits = []
        for neg, i, j, term in cands:
            if any(i < b and a < j for a, b in taken):
                continue
            taken.append((i, j))
            s, p, t, _, label, _, _ = paras[i]
            m = pat.search(t)
            a = max(0, m.start() - 35)
            snip = t[a:a + SNIPPET]
            snip = ("…" if a > 0 else "") + snip + ("…" if a + SNIPPET < len(t) else "")
            if label not in headings:
                headings[label] = len(headings)
            hits.append([s, p, j - i, term, headings[label], snip])
            if len(hits) >= MAX_HITS:
                break
        if hits:
            result[slug] = hits
    return result


def build() -> dict:
    slugs = known_slugs()
    missing = sorted(s for s in TOPICS if s not in slugs)
    if missing:
        sys.exit(f"topic slugs not in the KB: {missing}")
    pats = {slug: compile_terms(terms) for slug, (_, terms) in TOPICS.items()}
    groups: dict[str, list[str]] = {}
    for slug, (g, _) in TOPICS.items():
        groups.setdefault(g, []).append(slug)
    books = library_books()
    topics: dict[str, dict] = {}
    for b in books:
        secs = epub_sections(EBOOKS / b["file"])
        b["sections"] = len(secs)
        headings: dict[str, int] = {}
        for slug, hits in index_book(secs, pats, groups, headings).items():
            topics.setdefault(slug, {})[b["id"]] = hits
        b["headings"] = list(headings)
    return {
        "version": 1,
        "unit": "section = OEBPS/chap_NNN.xhtml in name order; paragraph = non-empty h1/h2/h3/p/dt/dd/li block; "
                f"passage = up to {PASSAGE_PARAS} paragraphs (~{PASSAGE_WORDS} words) from the hit paragraph",
        "hit": ["section", "paragraph", "paragraphCount", "term", "headingIndex (into books[].headings)", "snippet"],
        "books": books,
        "topics": dict(sorted(topics.items())),
    }


def main() -> None:
    global DEBUG
    DEBUG = next((a.split("=", 1)[1] for a in sys.argv if a.startswith("--debug=")), "")
    data = json.dumps(build(), ensure_ascii=False, separators=(",", ":"), sort_keys=False) + "\n"
    if "--check" in sys.argv:
        if not OUT.is_file() or OUT.read_text(encoding="utf-8") != data:
            sys.exit(f"{OUT} is stale; run scripts/build_source_index.py")
        print("source index up to date")
        return
    OUT.write_text(data, encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)} ({len(data.encode()):,} bytes)")


if __name__ == "__main__":
    main()
