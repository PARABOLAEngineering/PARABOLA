#!/usr/bin/env python3
"""Build the curated reading list & channels dataset used by the app and the site.

Counts are computed from the long-form knowledgebase expansions
(`assets/knowledge/kb_expansions.json`, 155 articles) unless an entry says
otherwise. A citation's "prefix" is the text before the em-dash separator, e.g.
"David Frawley — Astrology of the Seers" -> prefix "David Frawley".
`articles` = distinct expansion articles citing any listed prefix (or containing
any listed substring); `citations` = distinct full citation strings.

Only links manually verified on 2026-12-28 (HTTP 200, or a browser-verified
official page that answers bots with 403) are emitted. Nothing is guessed:
the Sam Geppi entry intentionally reports 0 expansion citations, because that
is what the data says (he is mentioned in guide research notes only).
"""

from __future__ import annotations

import json
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "deptoftheunseen-science"
EXPANSIONS = ROOT / "assets/knowledge/kb_expansions.json"
MANSIONS = ROOT / "assets/knowledge/kb_mansions.json"
VERIFIED_AT = "2026-12-28"

# group id -> (heading, lede)   [the app localises headings via kbReadingGroup* keys]
GROUPS = [
    (
        "channels",
        "Podcasts & YouTube channels",
        "The shows and channels whose episodes the knowledgebase cites most. Links go to the creators' own sites and channels.",
    ),
    (
        "books",
        "Modern books & authors",
        "The contemporary authors PARABOLA's editors leaned on hardest. Representative works are the ones those citations name.",
    ),
    (
        "classical",
        "Classical texts & translations",
        "Ancient and early-modern works in the translations the knowledgebase cites.",
    ),
    (
        "web",
        "Websites & research notes",
        "Long-running astrology websites the research notes draw on.",
    ),
    (
        "academic",
        "Astronomy references",
        "Institutional astronomy references linked from individual knowledgebase articles.",
    ),
]

# Each entry: id, group, name, detail, prefixes and/or contains (counting),
# examples (representative cited works), links [(label, url)], note (optional),
# count_from ("expansions" default, "mansions", or "manual" -> articles=null).
CURATED = [
    # ---------------------------------------------------------------- channels
    {
        "id": "chris-brennan",
        "group": "channels",
        "name": "Chris Brennan — The Astrology Podcast",
        "detail": "Weekly podcast and video show on the history, philosophy and techniques of astrology.",
        "prefixes": ["Chris Brennan and guests"],
        "examples": [
            "Ep. 196: Talking with Vedic Astrologer James Braha (2023)",
            "Hellenistic Astrology: The Study of Fate and Fortune (2017) — book, cited separately",
        ],
        "links": [
            ("Website", "https://theastrologypodcast.com/"),
            ("YouTube", "https://www.youtube.com/@theastrologypodcast"),
        ],
    },
    {
        "id": "astrology-hub",
        "group": "channels",
        "name": "Astrology Hub — Amanda Walsh",
        "detail": "Interviews and teaching episodes with practising astrologers (cited as Amanda Pool Walsh).",
        "prefixes": ["Astrology Hub (Amanda Pool Walsh) and guests"],
        "examples": [
            "Episode 0667: Vedic vs Western Astrology — What's the Difference?",
            "Weekly astrological weather episodes with guest astrologers",
        ],
        "links": [
            ("Website", "https://astrologyhub.com/"),
            ("YouTube", "https://www.youtube.com/@AstrologyHubPod"),
        ],
    },
    {
        "id": "big-sky-astrology",
        "group": "channels",
        "name": "April Elliott Kent — Big Sky Astrology",
        "detail": "Podcast, essays and books, including Astrological Transits.",
        "prefixes": ["April Elliott Kent"],
        "examples": [
            "Big Sky Astrology Podcast episodes",
            "Astrological Transits: The Beginner's Guide to Using Planetary Cycles to Plan and Predict Your Life",
        ],
        "links": [
            ("Website", "https://bigskyastrology.com/"),
            ("YouTube", "https://www.youtube.com/@BigSkyAstrology"),
        ],
    },
    {
        "id": "adam-elenbaas",
        "group": "channels",
        "name": "Adam Elenbaas — Nightlight Astrology",
        "detail": "Daily and weekly horoscopes, livestreams and lectures. Citations also appear under two misspelt surnames (Elenbass, Ellenbas); normalised here.",
        "prefixes": [
            "Adam Elenbaas",
            "Adam Elenbass",
            "Adam Ellenbas",
            "Adam Elenbaas and Ari Moshe Wolfe",
        ],
        "examples": [
            "Venus Conjunct Saturn in Pisces: Horoscopes for all 12 Signs (2025)",
            "A Uranian Week Ahead (2024)",
        ],
        "links": [
            ("Website", "https://nightlightastrology.com/"),
            ("YouTube", "https://www.youtube.com/@Adam-Elenbaas"),
        ],
    },
    {
        "id": "vic-dicara",
        "group": "channels",
        "name": "Vic DiCara — Vic DiCara's Astrology",
        "detail": "Video teaching on Vedic astrology and the nakshatras, built around his book 27 Stars, 27 Gods.",
        "contains": ["Vic DiCara"],
        "examples": ["27 Stars, 27 Gods: The Astrological Mythology of Ancient India"],
        "links": [
            ("Website", "https://www.vicdicara.com/"),
            ("YouTube", "https://www.youtube.com/@VicDiCaraAstrology"),
        ],
    },
    {
        "id": "sam-geppi",
        "group": "channels",
        "name": "Sam Geppi — Vedic Astrology Teacher",
        "detail": "Vedic astrology teaching channel, mentioned in the research notes behind the Vedic-sign guide.",
        "prefixes": ["Sam Geppi"],
        "examples": ["YouTube teaching on the tropical/sidereal zodiac debate"],
        "links": [("YouTube", "https://www.youtube.com/@vedicastrologyteacher")],
        "note": "Mentioned in guide research notes; no knowledgebase expansion citation yet.",
    },
    # ------------------------------------------------------------------- books
    {
        "id": "bv-raman",
        "group": "books",
        "name": "B. V. Raman (Bangalore Venkata Raman)",
        "detail": "Modern Jyotish teacher and prolific translator/editor; cited under both name forms.",
        "prefixes": [
            "B. V. Raman",
            "Bangalore Venkata Raman",
            "Bangalore Venkata Raman (editor), with Gayatri Devi Vasudev",
        ],
        "examples": [
            "Muhurtha (Electional Astrology)",
            "How to Judge a Horoscope, Volume Two (1992)",
        ],
        "links": [],
    },
    {
        "id": "david-frawley",
        "group": "books",
        "name": "David Frawley",
        "detail": "Vedic astrology and Ayurveda.",
        "prefixes": ["David Frawley"],
        "examples": ["Astrology of the Seers", "Ayurvedic Astrology: Self-Healing through the Stars (2007)"],
        "links": [],
    },
    {
        "id": "joanna-woolfolk",
        "group": "books",
        "name": "Joanna Martine Woolfolk",
        "detail": "Popular reference astrology.",
        "prefixes": ["Joanna Martine Woolfolk"],
        "examples": ["The Only Astrology Book You'll Ever Need (2008)"],
        "links": [],
    },
    {
        "id": "james-lewis",
        "group": "books",
        "name": "James R. Lewis",
        "detail": "Reference and survey writing on astrology.",
        "prefixes": ["James R. Lewis"],
        "examples": ["The Astrology Book: The Encyclopedia of Heavenly Influences (2003)"],
        "links": [],
    },
    {
        "id": "demetra-george",
        "group": "books",
        "name": "Demetra George",
        "detail": "Hellenistic technique, asteroids and the goddess traditions.",
        "prefixes": ["Demetra George"],
        "examples": [
            "Ancient Astrology in Theory and Practice, Vol. I (2019) and Vol. II (2022)",
            "Asteroid Goddesses",
        ],
        "links": [],
    },
    {
        "id": "michael-erlewine",
        "group": "books",
        "name": "Michael Erlewine",
        "detail": "Popular and cross-cultural astrology (including Tibetan astrology).",
        "prefixes": ["Michael Erlewine"],
        "examples": ["Tibetan Astrology (2007)", "Astrology's Mirror: Full-Phase Aspects (2007)"],
        "links": [],
    },
    {
        "id": "joni-patry",
        "group": "books",
        "name": "Joni Patry",
        "detail": "Vedic astrology for Western readers.",
        "prefixes": ["Joni Patry"],
        "examples": ["Eastern Astrology for Western Minds"],
        "links": [],
    },
    {
        "id": "nicholas-devore",
        "group": "books",
        "name": "Nicholas deVore",
        "detail": "Mid-century encyclopaedic astrology.",
        "prefixes": ["Nicholas deVore"],
        "examples": ["Encyclopedia of Astrology (1947)"],
        "links": [],
    },
    {
        "id": "robert-hand",
        "group": "books",
        "name": "Robert Hand",
        "detail": "Chart interpretation and predictive techniques.",
        "prefixes": ["Robert Hand"],
        "examples": ["Horoscope Symbols (1997)", "Planets in Transit: Life Cycles for Living (1983)"],
        "links": [],
    },
    {
        "id": "austin-coppock",
        "group": "books",
        "name": "Austin Coppock",
        "detail": "Decans, images and traditional techniques.",
        "prefixes": ["Austin Coppock"],
        "examples": ["36 Faces (2014)"],
        "links": [],
    },
    {
        "id": "bernadette-brady",
        "group": "books",
        "name": "Bernadette Brady",
        "detail": "Predictive astrology and fixed stars.",
        "prefixes": ["Bernadette Brady"],
        "examples": [
            "Predictive Astrology (2022)",
            "Brady's Book of Fixed Stars (1998)",
        ],
        "links": [],
    },
    {
        "id": "donna-cunningham",
        "group": "books",
        "name": "Donna Cunningham",
        "detail": "Chart interpretation and the outer planets.",
        "prefixes": ["Donna Cunningham"],
        "examples": [
            "An Astrological Guide to Self-Awareness (2005)",
            "The Outer Planets and Inner Life (2004)",
        ],
        "links": [],
    },
    {
        "id": "chang-meleen",
        "group": "books",
        "name": "T. Susan Chang & M. M. Meleen",
        "detail": "Tarot symbolism and Golden Dawn correspondences.",
        "prefixes": ["T. Susan Chang & M. M. Meleen"],
        "examples": ["Tarot Deciphered: Decoding Esoteric Symbolism in Modern Tarot (2021)"],
        "links": [],
    },
    {
        "id": "isabel-hickey",
        "group": "books",
        "name": "Isabel M. Hickey",
        "detail": "Vocational and life-work astrology.",
        "prefixes": ["Isabel M. Hickey"],
        "examples": ["Astrology: A Cosmic Science (1992)"],
        "links": [],
    },
    {
        "id": "dane-rudhyar",
        "group": "books",
        "name": "Dane Rudhyar",
        "detail": "Humanistic astrology.",
        "prefixes": ["Dane Rudhyar"],
        "examples": ["Person-Centered Astrology (1985)", "The Astrology of Transformation (1980)"],
        "links": [],
    },
    {
        "id": "stephen-arroyo",
        "group": "books",
        "name": "Stephen Arroyo",
        "detail": "Psychological astrology and the elements.",
        "prefixes": ["Stephen Arroyo"],
        "examples": ["Astrology, Psychology, and the Four Elements (1975)"],
        "links": [],
    },
    {
        "id": "march-mcevers",
        "group": "books",
        "name": "Marion D. March & Joan McEvers",
        "detail": "The long-running teaching series The Only Way to Learn Astrology.",
        "prefixes": ["Marion D. March & Joan McEvers"],
        "examples": ["The Only Way to Learn Astrology, Volume I: Basic Principles (1981)"],
        "links": [],
    },
    # ---------------------------------------------------------------- classical
    {
        "id": "picatrix",
        "group": "classical",
        "name": "Picatrix — translated by John Michael Greer & Christopher Warnock",
        "detail": "The medieval Arabic grimoire of astral magic in English translation.",
        "prefixes": ["John Michael Greer and Christopher Warnock (translators)"],
        "examples": ["Picatrix: Liber Atratus, Books I & II (2012)"],
        "links": [],
    },
    {
        "id": "abu-mashar",
        "group": "classical",
        "name": "Abū Maʿšar — translated by Keiji Yamamoto & Charles Burnett",
        "detail": "The Great Introduction, the founding text of Arabic astrology.",
        "prefixes": ["Abū Maʿšar, edited and translated by Keiji Yamamoto and Charles Burnett"],
        "examples": ["The Great Introduction to Astrology (2019)"],
        "links": [],
    },
    {
        "id": "william-ramesey",
        "group": "classical",
        "name": "William Ramesey",
        "detail": "Restoration astrology in England.",
        "prefixes": [
            "William Ramesey (Ramsey)",
            "William Ramesey, edited and annotated by Kim Farnell",
        ],
        "examples": ["Astrologia Restaurata; or, Astrologie Restored (1653)"],
        "links": [],
    },
    {
        "id": "varahamihira",
        "group": "classical",
        "name": "Varāhamihira",
        "detail": "The classical Indian synthesis: natal astrology and the greater omens.",
        "prefixes": [
            "Varahamihira",
            "Varahamihira; translated by N. Chandambarai Iyer, B.A., F.T.S.",
        ],
        "examples": ["Brihat Jataka (1885)", "Brihat Samhita (1884)"],
        "links": [],
    },
    {
        "id": "agrippa",
        "group": "classical",
        "name": "Heinrich Cornelius Agrippa — translated by Eric Purdue",
        "detail": "The Renaissance occult philosophy, in modern translation.",
        "prefixes": ["Heinrich Cornelius Agrippa, translated by Eric Purdue"],
        "examples": ["Three Books of Occult Philosophy (2021)"],
        "links": [],
    },
    {
        "id": "parashara",
        "group": "classical",
        "name": "Parāśara — translated by R. Santhanam",
        "detail": "The foundational Jyotish text on the Lagna, planets and dashas.",
        "prefixes": [
            "Maharishi Parashara, translated by R. Santhanam",
            "Parashara (translated by R. Santhanam)",
        ],
        "examples": ["Brihat Parashara Hora Shastra (1984)"],
        "links": [],
    },
    {
        "id": "william-lilly",
        "group": "classical",
        "name": "William Lilly",
        "detail": "The English horary and natal tradition at its most influential.",
        "prefixes": ["William Lilly"],
        "examples": ["Christian Astrology (1659)"],
        "links": [],
    },
    {
        "id": "sphujidhvaja",
        "group": "classical",
        "name": "Sphujidhvaja — translated by David Pingree",
        "detail": "The Yavanajataka, where Greek astrology first meets India.",
        "prefixes": ["Sphujidhvaja; translated by David Pingree"],
        "examples": ["The Yavanajataka of Sphujidhvaja (1978)"],
        "links": [],
    },
    {
        "id": "guido-bonatti",
        "group": "classical",
        "name": "Guido Bonatti — translated by Benjamin N. Dykes",
        "detail": "The medieval Latin synthesis of astrology.",
        "prefixes": ["Guido Bonatti, translated by Benjamin N. Dykes"],
        "examples": ["Bonatti on Mundane Astrology (2010)"],
        "links": [],
    },
    # ---------------------------------------------------------------------- web
    {
        "id": "skyscript",
        "group": "web",
        "name": "Skyscript — Deborah Houlding",
        "detail": "Traditional astrology articles, texts and glossary, hosted and edited by Deborah Houlding.",
        "contains": ["Skyscript"],
        "examples": ["Skyscript articles and glossary (research notes)"],
        "links": [("Website", "https://www.skyscript.co.uk/")],
    },
    {
        "id": "renaissance-astrology",
        "group": "web",
        "name": "Renaissance Astrology — Christopher Warnock",
        "detail": "Translations and studies of Picatrix and the Arabic lunar mansions.",
        "contains": ["renaissanceastrology.com"],
        "count_from": "mansions",
        "examples": ["Lunar mansion texts and translations"],
        "links": [("Website", "https://renaissanceastrology.com/")],
    },
    # ----------------------------------------------------------------- academic
    {
        "id": "nasa",
        "group": "academic",
        "name": "NASA Science",
        "detail": "Astronomy fact sheets linked from the body and sign articles.",
        "count_from": "manual",
        "examples": ["Solar System exploration fact sheets"],
        "links": [("Website", "https://science.nasa.gov/")],
        "note": "Linked per-article rather than counted in the expansions.",
    },
]


def prefix_of(citation: str) -> str:
    text = " ".join(citation.split())
    for sep in (" \u2014 ", " - "):
        if sep in text:
            return text.split(sep, 1)[0].strip()
    return text


def expansion_pairs() -> list[tuple[str, str]]:
    data = json.loads(EXPANSIONS.read_text(encoding="utf-8"))
    pairs: list[tuple[str, str]] = []
    for slug, entry in data.items():
        for s in entry.get("sources") or []:
            pairs.append((slug, s))
        for d in entry.get("disagreements") or []:
            for s in d.get("sources") or []:
                pairs.append((slug, s))
    return pairs


def mansion_pairs() -> list[tuple[str, str]]:
    data = json.loads(MANSIONS.read_text(encoding="utf-8"))
    pairs: list[tuple[str, str]] = []
    for slug, entry in data.items():
        if isinstance(entry, dict):
            for s in entry.get("sources") or []:
                pairs.append((slug, s))
    return pairs


def count_entry(entry: dict, pairs: list[tuple[str, str]]) -> tuple[int, int]:
    prefixes = set(entry.get("prefixes") or [])
    needles = [n.lower() for n in entry.get("contains") or ()]
    articles: set[str] = set()
    citations: set[str] = set()
    for slug, citation in pairs:
        clean = " ".join(citation.split())
        if prefixes and prefix_of(clean) in prefixes:
            articles.add(slug)
            citations.add(clean)
        elif needles and any(n in clean.lower() for n in needles):
            articles.add(slug)
            citations.add(clean)
    return len(articles), len(citations)


def build() -> dict:
    exp_pairs = expansion_pairs()
    man_pairs = mansion_pairs()
    entries = []
    for raw in CURATED:
        entry = dict(raw)
        source = entry.pop("count_from", "expansions")
        if source == "manual":
            entry["articles"] = None
            entry["citations"] = None
        else:
            pairs = man_pairs if source == "mansions" else exp_pairs
            articles, citations = count_entry(entry, pairs)
            entry["articles"] = articles
            entry["citations"] = citations
        entry["links"] = [{"label": label, "url": url} for label, url in raw["links"]]
        entries.append(entry)
    return {
        "version": 1,
        "verifiedAt": VERIFIED_AT,
        "countBasis": "Distinct knowledgebase articles citing the source in kb_expansions.json (mansions for Renaissance Astrology).",
        "groups": [{"id": gid, "title": title, "lede": lede} for gid, title, lede in GROUPS],
        "entries": entries,
    }


def esc(text: str) -> str:
    return (
        text.replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace('"', "&quot;")
    )


def render_site_page(data: dict) -> str:
    by_group: dict[str, list[dict]] = {}
    for e in data["entries"]:
        by_group.setdefault(e["group"], []).append(e)

    sections = []
    for group in data["groups"]:
        rows = []
        for e in by_group.get(group["id"], []):
            links = ""
            if e["links"]:
                links = ' <span class="kb-buy">' + " · ".join(
                    f'<a href="{esc(l["url"])}" rel="noopener">{esc(l["label"])}</a>'
                    for l in e["links"]
                ) + "</span>"
            cited = (
                f'Cited in {e["articles"]} articles.'
                if e["articles"] is not None
                else "Linked from individual articles."
            )
            note = f' <em>{esc(e["note"])}</em>' if e.get("note") else ""
            examples = "; ".join(esc(x) for x in e["examples"])
            rows.append(
                f'        <article>\n          <h3>{esc(e["name"])}{links}</h3>\n'
                f'          <p>{esc(e["detail"])} {cited}{note}</p>\n'
                f'          <p><em>{examples}</em></p>\n        </article>'
            )
        sections.append(
            f'  <section class="section" aria-labelledby="{group["id"]}-title">\n'
            f'    <div class="wrap">\n'
            f'      <h2 class="section-title" id="{group["id"]}-title">{esc(group["title"])}</h2>\n'
            f'      <p class="lede">{esc(group["lede"])}</p>\n'
            + "\n".join(rows)
            + "\n    </div>\n  </section>"
        )

    return f"""<!doctype html>
<html lang="en" class="no-js">
<head>
<!-- include:head -->
<title>Reading List &amp; Channels · Department of the Unseen</title>
<meta name="description" content="The modern books, podcasts and YouTube channels the PARABOLA knowledgebase actually cites — grouped, counted and linked to the creators' own sites.">
<link rel="canonical" href="{{{{site.url}}}}/reading-list/">
<meta property="og:type" content="website">
<meta property="og:title" content="Reading list &amp; channels">
<meta property="og:description" content="The modern books, podcasts and YouTube channels cited across the PARABOLA knowledgebase, with links to the creators' own sites.">
<meta property="og:url" content="{{{{site.url}}}}/reading-list/">
<meta property="og:image" content="{{{{site.url}}}}/assets/img/og-default.png">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="The Department of the Unseen emblem beside the line: Some things deserve better instruments.">
</head>
<body data-nav="kb">
<!-- include:header -->
<main id="main">
  <header class="page-head">
    <div class="wrap">
      <h1>Reading list &amp; channels.</h1>
      <p class="lede">PARABOLA's knowledgebase is unusually well read: the articles lean on classical texts, modern books and a great deal of recorded teaching. This page gathers the modern voices — the podcasts, channels, authors and sites behind those citations — in one place, with links to their own sites. Counts are the number of long-form knowledgebase articles citing each source.</p>
      <div class="prose">
        <p>If you are one of the people listed here and would like to talk — a correction, a collaboration, or simply to say hello — write to <a href="mailto:{{{{site.email}}}}">{{{{site.email}}}}</a>.</p>
      </div>
    </div>
  </header>
{chr(10).join(sections)}
</main>
<!-- include:footer -->
</body>
</html>
"""


def main() -> None:
    data = build()
    payload = json.dumps(data, ensure_ascii=False, indent=2) + "\n"
    (ROOT / "assets/knowledge/reading_list.json").write_text(payload, encoding="utf-8")
    flutter_out = ROOT / "flutter_ui/assets/knowledge/reading_list.json"
    flutter_out.parent.mkdir(parents=True, exist_ok=True)
    flutter_out.write_text(payload, encoding="utf-8")
    site_out = SITE / "src/reading-list/index.html"
    site_out.parent.mkdir(parents=True, exist_ok=True)
    site_out.write_text(render_site_page(data), encoding="utf-8")
    counts = Counter(e["group"] for e in data["entries"])
    print(f"wrote {len(data['entries'])} entries {dict(counts)}")
    for e in data["entries"]:
        print(f"  {e['group']:<10} {str(e['articles']):>4}  {e['name']}")


if __name__ == "__main__":
    main()
