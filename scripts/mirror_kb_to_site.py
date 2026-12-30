#!/usr/bin/env python3
"""Publish the PARABOLA knowledgebase on deptoftheunseen.science/kb, inside the site in ./deptoftheunseen-science.

  scripts/mirror_kb_to_site.py              build the site, add the knowledgebase, deploy if anything changed
  scripts/mirror_kb_to_site.py --no-deploy  build only (preview: cd deptoftheunseen-science && npx wrangler dev)
  scripts/mirror_kb_to_site.py --ping       resend pages IndexNow refused last time
  scripts/mirror_kb_to_site.py --test       self-check

Runs the site's own build (node build.mjs), then writes the knowledgebase into dist/kb wrapped in the site's header and
footer, so it shares the site's look and Worker. Pages are generated, never committed (dist/kb is git-ignored).

For search engines and LLMs: canonical and hreflang links, Open Graph tags, schema.org Article JSON-LD with the sources
as citations, a dated sitemap listed in robots.txt, a Markdown copy of every English article, /llms.txt and
/llms-full.txt, and an editorial page saying how the articles are written.

Cloudflare free tier: the site is a Worker with static assets and no code, so page views are free static requests.
A version may hold 20,000 files of up to 25 MiB each: each article is one HTML file using the site's cached CSS (pictures
stay in the app, which the pages point to), the build stops before 19,000 files or an oversized file, and it deploys only when the
output changed. Articles people add in their own app are never published.
"""
import hashlib, html, json, re, secrets, shutil, subprocess, sys, urllib.parse, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "deptoftheunseen-science"
DIST = SITE / "dist"
OUT = DIST / "kb"
HOST = "https://deptoftheunseen.science"
BIN = ROOT / "target/release/parabola"
LANGS = ["en", "es", "fr", "pt_BR", "ru", "el", "ar", "hi", "bn", "mr", "ta", "ja", "ko", "zh_Hans", "zh_Hant"]
NAMES = {"en": "English", "es": "Español", "fr": "Français", "pt_BR": "Português (Brasil)", "ru": "Русский", "el": "Ελληνικά", "ar": "العربية",
         "hi": "हिन्दी", "bn": "বাংলা", "mr": "मराठी", "ta": "தமிழ்", "ja": "日本語", "ko": "한국어", "zh_Hans": "简体中文", "zh_Hant": "繁體中文"}
LABELS = {"astronomy": "kbSectionAstronomy", "astrology": "kbSectionAstrologyContext", "notes": "toolKbPracticalNotesHeading", "facts": "kbFactsGeneralHeading",
          "factoids": "kbSectionFactoids", "depth": "kbSectionInDepth", "terms": "kbSectionClarifyingTerms", "disagree": "kbSectionDisagreements", "sources": "toolKbSourcesHeading", "related": "toolKbRelatedHeading"}
MAX_FILES, MAX_BYTES = 19_000, 25 * 1024 * 1024
CSS = ".kb-facts{margin:0;display:grid;gap:0;max-width:68ch;border:1px solid var(--rule);border-radius:4px;background:rgb(21 25 35 / .35);overflow:hidden}.kb-facts>div{display:grid;grid-template-columns:minmax(8rem,14rem) minmax(0,1fr);gap:var(--space-4);padding:.8rem 1rem;margin:0;border-bottom:1px solid var(--rule)}.kb-facts>div:last-child{border-bottom:0}.kb-facts dt{font:500 .8125rem/1.45 var(--mono);color:var(--silver);margin:0}.kb-facts dd{margin:0;font-size:.98rem;line-height:1.6;color:var(--archive)}.kb-langs{display:flex;flex-wrap:wrap;gap:.4rem 1rem;margin-top:1.5rem}@media(max-width:40rem){.kb-facts>div{grid-template-columns:1fr;gap:.2rem}}"
HUB_DIR = {"years_of_life": "years", "sabian_symbols": "sabian"}  # categories whose articles live in another folder
CAT_EN = {  # category: (page heading, introduction, title pattern for its English articles: {s} short name, {f} full title, {n} house number)
    "bodies": ("Planets and Luminaries", "The Sun, Moon and planets: what each one signifies in Western, Hellenistic and Vedic astrology, with the astronomy behind it.", "{s} in Astrology: Meaning and Astronomy"),
    "signs": ("The Twelve Zodiac Signs", "Aries to Pisces: elements, modalities, rulers and dignities, and where the tropical and sidereal zodiacs place them.", "{s} Zodiac Sign: Traits, Meaning, Rulers and Traditions"),
    "houses": ("The Twelve Houses", "The twelve houses (bhāvas) of the horoscope: what each one governs, explained across Hellenistic, medieval, modern and Vedic practice.", "{n} House in Astrology: Meaning and Traditions"),
    "aspects": ("Aspects", "The angles between planets, from the classical Ptolemaic aspects to the minor ones, with their orbs and meanings.", "{s} Aspect in Astrology: Meaning and Orbs"),
    "stars": ("Fixed Stars", "The bright stars astrologers have read since Babylon: their positions, natures, lore and the traditions behind them.", "{s} Fixed Star in Astrology: Meaning and Lore"),
    "nakshatras": ("The 27 Nakshatras, Explained", "The lunar mansions of Vedic astrology: their lords, deities, symbols and uses in Jyotish.", "{s} Nakshatra: Meaning, Lord and Deity"),
    "mansions": ("The 28 Lunar Mansions", "The Moon's stations in Arabic, Indian and Chinese astrology: where they came from and how astrologers use them.", "{s}: Lunar Mansions in Astrology"),
    "decans": ("The 36 Decans, Explained", "The ten-degree faces of the zodiac, explained: their rulers and meanings, from Egyptian star clocks to Hellenistic and Renaissance astrology.", "{f}: Decan Meaning and Rulers"),
    "sabian_symbols": ("The 360 Sabian Symbols", "A symbolic image for every degree of the zodiac, with its interpretation.", "Sabian Symbol {f}"),
    "years_of_life": ("Years of Life and Profections", "Each year of life from birth to 120 through annual profections: the house, sign and time lord it activates.", "{f}: Annual Profections"),
    "transits": ("Returns and Transits", "Planetary returns and major transits, such as the Saturn return, and when they fall in a life.", "{s} in Astrology: Meaning and Timing"),
    "lunations": ("Moon Phases", "The eight phases of the Moon's cycle and what astrologers read in each.", "{s} in Astrology: Meaning"),
    "cycles": ("Mundane Cycles", "The long planetary cycles used to read history and world events, such as the Jupiter–Saturn great conjunctions.", "{s}: Astrological Cycle and History"),
    "traditions": ("Traditions, Techniques and Terms", "Schools of astrology and their techniques and vocabulary, from Hellenistic sect and lots to Vedic, financial, medical and Appalachian almanac astrology.", "{s}: Astrology Terms and History"),
    "astronomy": ("Astronomy for Astrologers", "The astronomy behind the chart: the galactic centre, precession, the ecliptic and more.", "{s}: Astronomy for Astrologers"),
    "comets": ("Comets", "Comets as astronomers and astrologers have recorded them, from ancient omens to modern orbits.", "{s} in Astrology: Omens and Astronomy"),
    "stargazing": ("Stargazing", "Seeing the real sky: twilight and darkness, the Milky Way, planets, meteor showers, the Moon, eclipses, aurora and dark skies.", "{f}"),
}
CAT_ORDER = ["bodies", "signs", "houses", "aspects", "stars", "nakshatras", "mansions", "decans", "transits", "lunations", "cycles", "traditions", "astronomy", "stargazing", "comets", "sabian_symbols", "years_of_life"]
SUMMARIES = SITE / "content/kb/summaries.json"  # plain-language summaries, from scripts/kb_summaries.py
INDEXNOW = SITE / "src/indexnow.txt"  # public key file for IndexNow (Bing, Yandex, Seznam, Naver)
ORG = {"@type": "Organization", "name": "Department of the Unseen", "url": HOST}
REPO = "https://github.com/parabolaengineering/parabola"
esc = html.escape
tag = lambda lang: lang.replace("_", "-")


ENGLISH = set()  # every English string of the knowledgebase, filled by build(), to find what a translation left in English
norm = lambda s: " ".join(s.split()).rstrip(".")


def strings(x):
    """Every piece of text in an article, paragraph by paragraph."""
    if isinstance(x, str): yield from (norm(p) for p in re.split(r"\n\s*\n", x))
    elif isinstance(x, (list, dict)):
        for v in (x.values() if isinstance(x, dict) else x): yield from strings(v)


def said(lang):
    """Like esc, but text still in English on a translated page says so, or a screen reader reads it with the wrong voice."""
    def e(s):
        s = s or ""
        return f'<span lang="en">{esc(s)}</span>' if lang != "en" and re.search(r"[A-Za-z]{3}", s) and norm(s) in ENGLISH else esc(s)
    return e


def en(lang):
    """Marks a block that is written in English on every page."""
    return "" if lang == "en" else ' lang="en" dir="ltr"'


def page_path(lang, slug):
    """kb://bodies/saturn -> <lang>/bodies/saturn.html, the file under dist/kb."""
    return f"{lang}/" + re.sub(r"[^A-Za-z0-9/_.-]+", "-", slug.removeprefix("kb://")).strip("-/") + ".html"


def url(path):
    """The address the site serves a dist/kb file at (its Worker drops .html and index.html)."""
    return "/kb/" + re.sub(r"(index)?\.html$", "", path)


def updated():
    """Date of the last committed knowledgebase change, so the article pages only change when the articles do."""
    r = subprocess.run(["git", "log", "-1", "--format=%cs", "--", "assets/knowledge", "crates/parabola-store/src"], cwd=ROOT, capture_output=True, text=True)
    return r.stdout.strip() or "2026-01-01"


def labels(lang):
    arb = ROOT / "flutter_ui/lib/l10n"
    en, loc = json.loads((arb / "app_en.arb").read_text()), json.loads((arb / f"app_{lang}.arb").read_text()) if (arb / f"app_{lang}.arb").exists() else {}
    return {k: re.sub(r"\s*\(?\{[^}]*\}[^)]*\)?", "", loc.get(v) or en[v]).strip() for k, v in LABELS.items()}


def articles(lang):
    raw = subprocess.check_output([str(BIN), "kb", "list", "--json", "--lang", lang], text=True)
    return [a for a in json.loads(raw) if not a.get("isUserContributed")]


def hub_path(lang, cat):
    return f"{lang}/{HUB_DIR.get(cat, cat)}/index.html"


def cat_names(lang):
    """Category names as the app shows them in this language, without the counts."""
    f = ROOT / f"flutter_ui/assets/l10n/kb_{lang}.json"
    loc = json.loads(f.read_text()).get("categories", {}) if f.exists() else {}
    return lambda c: CAT_EN.get(c, (None,))[0] if lang == "en" and c in CAT_EN else re.sub(r"\s*\([^)]*\d[^)]*\)$", "", loc.get(c) or CAT_EN.get(c, (c.replace("_", " ").title(),))[0])


def seo_title(a, lang, cat):
    """English titles follow what people search for ("Saturn in Astrology: ..."); other languages keep the article title."""
    full = re.sub(r"^[^\w(]+", "", a["title"]).strip()
    if lang != "en" or a["category"] not in CAT_EN: return f'{a["title"]} · {cat} | PARABOLA'
    short = re.split(r" \(| — | - ", full)[0].strip()
    n = (re.search(r"\((\d+(?:st|nd|rd|th))\)", full) or [None, short])[1]
    return CAT_EN[a["category"]][2].format(s=short, f=full, n=n) + " | PARABOLA Knowledgebase"


TRADITION_HUBS = {"hellenistic": "kb://traditions/hellenistic-and-medieval-methods", "medieval": "kb://traditions/hellenistic-and-medieval-methods",
                  "jewish": "kb://traditions/jewish-and-kabbalistic-astrology", "uranian": "kb://traditions/uranian-midpoints-90-dial", "financial": "kb://traditions/financial-astrology", "medical": "kb://traditions/medical-astrology"}
NOT_BOOKS = re.compile(r"podcast|practitioner|nasa|jpl|iau|wikipedia|https?:|arabica|journal|catalog", re.I)


def buy(source):
    """A bookshop search link for printed books, so readers can buy the authors' own work."""
    if NOT_BOOKS.search(source) or " — " not in source: return ""
    return f' <a class="kb-buy" href="https://bookshop.org/search?keywords={urllib.parse.quote_plus(re.sub(r"[()]", " ", source.replace(" — ", " ")))}" rel="nofollow">Find this book</a>'


def crumbs(lang, items):
    """Visible breadcrumb and its schema.org BreadcrumbList. items: [(name, url)]."""
    e = said(lang); nav = '<nav class="article-meta" aria-label="Breadcrumb">' + "".join(f'<a href="{u}">{e(n)}</a>' for n, u in items[:-1]) + "</nav>"  # the page itself is the h1
    return nav, {"@type": "BreadcrumbList", "itemListElement": [{"@type": "ListItem", "position": i + 1, "name": n, "item": HOST + u} for i, (n, u) in enumerate(items)]}


def ld(*objs):
    return "".join(f'<script type="application/ld+json">{json.dumps({"@context": "https://schema.org", **o}, ensure_ascii=False).replace("</", "<\\/")}</script>' for o in objs)


def chrome():
    """The site's own head partial, and its header and footer as the site build rendered them."""
    built = (DIST / "about/index.html").read_text()
    header = re.search(r'<a class="skip-link".*?</header>', built, re.S)[0].replace(' aria-current="page"', "")
    header = header.replace('data-nav="kb"', 'data-nav="kb" aria-current="page"')
    return (SITE / "src/_partials/head.html").read_text(), header, re.search(r'<footer class="site-footer">.*?</footer>', built, re.S)[0]


def paras(text, e=esc):
    return "".join(f"<p>{e(p.strip())}</p>" for p in re.split(r"\n\s*\n", text or "") if p.strip())


def describe(a):
    """Search-result snippet: the opening of the astrology text, which answers "what does X mean"."""
    text = " ".join((a.get("astrology") or a.get("astronomy") or a.get("subtitle") or a["title"]).split())
    return text if len(text) <= 155 else text[:152].rsplit(" ", 1)[0].rstrip(",;:—") + "…"


def sources_of(a):
    return list(dict.fromkeys((a.get("sources") or []) + ((a.get("expansion") or {}).get("sources") or [])))


def shell(lang, title, head_extra, body, parts):
    head, header, footer = parts
    if lang != "en":
        for a in ('<a class="skip-link"', '<header class="site-header"', '<footer class="site-footer"'): header, footer = (x.replace(a, a + en(lang)) for x in (header, footer))
    return (f'<!doctype html><html lang="{tag(lang)}" class="no-js"{" dir=rtl" if lang == "ar" else ""}><head>{head}<title>{esc(title)}</title>{head_extra}'
            f'<style>{CSS}</style></head><body data-nav="kb">{header}<main id="main">{body}</main>{footer}</body></html>')


def seo(a, lang, here, date, title, trail, summary):
    link, desc = HOST + url(here), summary or describe(a)
    alt = "".join(f'<link rel="alternate" hreflang="{tag(l)}" href="{HOST}{url(page_path(l, a["slug"]))}">' for l in LANGS)
    alt += f'<link rel="alternate" hreflang="x-default" href="{HOST}{url(page_path("en", a["slug"]))}">'
    alt += f'<link rel="alternate" type="text/markdown" href="{HOST}/kb/{page_path("en", a["slug"])[:-5]}.md">'
    img = f"{HOST}/assets/img/og-default.png"
    hub = HOST + url(hub_path(lang, a["category"]))
    term = {"@type": "DefinedTerm", "name": re.sub(r"^[^\w(]+", "", a["title"]), "description": desc, "url": link,
            "inDefinedTermSet": {"@type": "DefinedTermSet", "name": trail["itemListElement"][1]["name"], "url": hub}}
    art = {"@type": "Article", "headline": title.split(" | ")[0][:110], "name": a["title"], "description": desc, "inLanguage": tag(lang), "url": link,
          "mainEntityOfPage": link, "dateModified": date, "author": ORG, "publisher": ORG, "image": img, "isAccessibleForFree": True,
          "license": "https://www.apache.org/licenses/LICENSE-2.0", "keywords": a.get("keywords") or [], "articleSection": a["category"],
          "citation": sources_of(a), "isPartOf": {"@type": "WebSite", "name": "PARABOLA Knowledgebase", "url": f"{HOST}/kb/en/"},
          **({} if a["category"] == "traditions" else {"about": term})}
    return (f'<meta name="description" content="{esc(desc)}"><meta name="robots" content="index,follow,max-snippet:-1,max-image-preview:large">'
            f'<link rel="canonical" href="{link}">{alt}<meta property="og:type" content="article"><meta property="og:title" content="{esc(title.split(" | ")[0])}">'
            f'<meta property="og:description" content="{esc(desc)}"><meta property="og:url" content="{link}"><meta property="og:image" content="{img}">'
            f'<meta property="og:locale" content="{lang}"><meta property="article:modified_time" content="{date}">'
            + ld(art, trail))


def render(a, lang, L, titles, date, parts, cat="", prev=None, nxt=None, summary=None):
    here, exp = page_path(lang, a["slug"]), a.get("expansion") or {}
    e = said(lang); sym = a.get("symbol") or ""; head = a["title"].replace(f"({sym} • ", "(") if sym else a["title"]  # the symbol is already in front
    cat = cat or a["category"]; hub = url(hub_path(lang, a["category"])); title = seo_title(a, lang, cat)
    nav, trail = crumbs(lang, [("PARABOLA Knowledgebase", f"/kb/{lang}/"), (cat, hub), (a["title"], url(here))])
    out = [f'<article{" data-pagefind-body" if lang == "en" else ""}><header class="article-head"><div class="wrap">{nav}',
           f'<h1 data-pagefind-weight="10"><span aria-hidden="true">{esc(sym)}</span> {e(a["title"]) if head == a["title"] else esc(head)}</h1><p class="lede" data-pagefind-weight="3">{e(a.get("subtitle"))}</p></div></header>',
           '<div class="wrap article-layout"><div class="article-body prose">']
    if summary: out.append(f'<div class="callout kb-brief"><h2 class="mark">In brief</h2><p>{esc(summary)}</p></div>')
    for key, field in (("notes", "preparationNotes"), ("astronomy", "astronomy"), ("astrology", "astrology")):
        if a.get(field): out.append(f'<h2>{esc(L[key])}</h2>{paras(a[field], e)}')
    if a.get("scienceFacts"):
        out.append(f'<h2>{esc(L["facts"])}</h2><dl class="kb-facts">' + "".join(f'<div><dt>{e(f["label"])}</dt><dd>{e(f["value"])}</dd></div>' for f in a["scienceFacts"]) + "</dl>")
    facts = [f for f in a.get("factoids") or [] if not f.get("isUserContributed")]
    if facts: out.append(f'<h2>{esc(L["factoids"])}</h2><ul>' + "".join(f'<li><strong>{e(f["term"])}</strong> ({e(f["tradition"])}): {e(f["text"])}</li>' for f in facts) + "</ul>")
    if exp.get("inDepth"): out.append(f'<h2>{esc(L["depth"])}</h2>{paras(exp.get("disambiguation"), e)}{paras(exp["inDepth"], e)}')
    if exp.get("ambiguities"):
        out.append(f'<h2>{esc(L["terms"])}</h2><ul>' + "".join(f'<li><strong>{e(t.get("term"))}</strong><ul>' + "".join(
            f'<li>{e(m.get("traditionOrAuthor"))}: {e(m.get("meaning"))}</li>' for m in t.get("meanings", [])) + "</ul></li>" for t in exp["ambiguities"]) + "</ul>")
    if exp.get("disagreements"):
        out.append(f'<h2>{esc(L["disagree"])}</h2><ul class="kb-disagree">' + "".join(
            f'<li><strong>{e(d["question"])}</strong> {e(d["books"].rstrip("."))}' + (f' ({esc("; ".join(d["sources"]))})' if d.get("sources") else "")
            + f'. {e(d["practitioners"])}</li>' for d in exp["disagreements"]) + "</ul>")
    if (srcs := sources_of(a)): out.append(f'<h2>{esc(L["sources"])}</h2><ol class="kb-sources">' + "".join(f"<li>{e(s)}{buy(s).replace("<a ", "<a lang=en ", 1) if lang != "en" else buy(s)}</li>" for s in srcs) + "</ol>")
    seen = [t for t in dict.fromkeys(f["tradition"] for f in facts) if t in TRADITION_HUBS and TRADITION_HUBS[t] != a["slug"]]
    if seen: out.append('<p class="kb-traditions"' + en(lang) + '>Traditions in this entry: ' + " · ".join(f'<a href="{url(page_path(lang, TRADITION_HUBS[t]))}">{esc(t.title())}</a>' for t in seen) + "</p>")
    related = [s for s in a.get("relatedSlugs") or [] if s in titles]
    if related: out.append(f'<h2>{esc(L["related"])}</h2><ul class="kb-related">' + "".join(f'<li><a href="{url(page_path(lang, s))}">{e(titles[s])}</a></li>' for s in related) + "</ul>")
    pager = (f'<a rel="prev" href="{url(page_path(lang, prev[0]))}">← {e(prev[1])}</a>' if prev else "<span></span>") + f'<a href="{hub}">{e(cat)}</a>' \
        + (f'<a rel="next" href="{url(page_path(lang, nxt[0]))}">{e(nxt[1])} →</a>' if nxt else "<span></span>")
    out.append(f'<nav class="kb-pager" aria-label="{esc(cat)}">{pager}</nav>')
    out.append(f'<div class="callout kb-app"{en(lang)}><h2 class="mark">Read it in PARABOLA</h2><p>For offline access, effortless navigation and the illustrations, '
               f'read this in PARABOLA, the free and open-source astrology app, beside your own chart.</p><p class="btn-row">'
               f'<a class="btn btn--signal" href="/parabola/#download">Download PARABOLA</a><a class="btn" href="{REPO}">Source on GitHub</a></p></div>')
    out.append(f'<section class="kb-cite"{en(lang)} aria-labelledby="cite-{lang}"><h2 id="cite-{lang}" class="mark">Cite this page</h2>'
               f'<p>Department of the Unseen. “{esc(a["title"]) if lang == "en" else f'<bdi lang="{tag(lang)}">{esc(a["title"])}</bdi>'}.” <cite>PARABOLA Knowledgebase</cite>, updated {date}. {HOST}{url(here)}</p></section>')
    out.append(f'<p class="article-meta"{en(lang)}>Updated <time datetime="{date}">{date}</time> · <a href="/kb/en/about">How these articles are written</a></p></div></div></article>')
    return here, shell(lang, title, seo(a, lang, here, date, title, trail, summary), "".join(out), parts)


def cards(lang, groups, names):
    """Category cards linking to each category page."""
    e = said(lang)
    return '<ul class="kb-cats" role="list">' + "".join(
        f'<li><a href="{url(hub_path(lang, c))}"><span>{len(groups[c])}</span><strong>{e(names(c))}</strong>'
        + (f"<small>{esc(CAT_EN[c][1])}</small>" if lang == "en" and c in CAT_EN else "") + "</a></li>" for c in ordered(groups)) + "</ul>"


# Articles shown above the categories on the homepage and the Knowledgebase index (seasonal or timely pieces).
FEATURED = ["kb://traditions/the-magi-and-the-star-of-bethlehem"]


def featured(lang, arts):
    """A card for each featured article this language has, in the category cards' style."""
    by = {a["slug"]: a for a in arts}; e = said(lang)
    picks = [by[s] for s in FEATURED if s in by]
    return ('<ul class="kb-cats kb-featured" role="list" aria-label="Featured">' + "".join(
        f'<li><a href="{url(page_path(lang, a["slug"]))}"><span aria-hidden="true">{esc(a.get("symbol") or "★")}</span><strong>{e(a["title"])}</strong>'
        f'<small>{e(a.get("subtitle"))}</small></a></li>' for a in picks) + "</ul>") if picks else ""


def ordered(groups):
    return sorted(groups, key=lambda c: (CAT_ORDER.index(c) if c in CAT_ORDER else 99, c))


def group(arts):
    groups = {}
    for a in arts: groups.setdefault(a["category"], []).append(a)
    return groups


def hreflangs(path_of):
    return "".join(f'<link rel="alternate" hreflang="{tag(l)}" href="{HOST}{url(path_of(l))}">' for l in LANGS) + f'<link rel="alternate" hreflang="x-default" href="{HOST}{url(path_of("en"))}">'


def index_page(lang, arts, parts):
    groups, names, e = group(arts), cat_names(lang), said(lang)
    langs = "".join(f'<a href="/kb/{l}/" hreflang="{tag(l)}" lang="{tag(l)}">{NAMES[l]}</a>' for l in LANGS)
    item = lambda a: f'<li data-k="{esc(" ".join(a.get("keywords") or []).lower())}"><a href="{url(page_path(lang, a["slug"]))}">{e(a["title"])}</a></li>'
    body = (f'<header class="article-head"><div class="wrap"><h1{en(lang)}>PARABOLA Knowledgebase</h1><p class="lede"{en(lang)}>{len(arts)} sourced articles on astrology and the astronomy behind it: '
            f'planets, signs, houses, aspects, fixed stars, nakshatras, lunar mansions, decans and the traditions that use them. Free to read in fifteen languages.</p>'
            f'<nav class="kb-langs" aria-label="Languages">{langs}</nav></div></header><div class="wrap">'
            + ('<div class="kb-search" data-pagefind-ui></div>'
               '<p class="kb-meta-links">' + "".join(f'<a href="/kb/en/{f}/">{n}</a> · ' for k, (f, n, _) in KINDS.items() if any(GUIDES.glob("*.json")) and any(
                   json.loads(g.read_text()).get("status") == "ready" and json.loads(g.read_text())["kind"] == k for g in GUIDES.glob("*.json")))
               + '<a href="/kb/en/about">How these articles are written</a> · <a href="/kb/en/changes">What’s new</a> · <a href="/tools/">Free sky tools</a></p>' if lang == "en" else "")
            + ("" if lang == "en" else '<div class="kb-filter" data-kb-filter lang="en" dir="ltr" hidden><label for="kb-q">Find an article</label><input id="kb-q" type="search" autocomplete="off" spellcheck="false">'
            '<p data-kb-count aria-live="polite"></p></div>') + f'{featured(lang, arts)}{cards(lang, groups, names)}<div class="prose" data-kb-list>'
            + "".join(f'<section><h2><a href="{url(hub_path(lang, c))}">{e(names(c))}</a></h2><ul>' + "".join(item(a) for a in groups[c]) + "</ul></section>" for c in ordered(groups))
            + "</div></div>")
    desc = f"Free astrology reference: {len(arts)} sourced articles on planets, signs, houses, aspects, fixed stars, nakshatras, lunar mansions, decans, Sabian symbols and astrological traditions."
    site = {"@type": "WebSite", "name": "PARABOLA Knowledgebase", "url": f"{HOST}/kb/en/", "inLanguage": [tag(l) for l in LANGS], "publisher": ORG, "description": desc}
    extra = (f'<meta name="description" content="{esc(desc)}"><link rel="canonical" href="{HOST}/kb/{lang}/">{hreflangs(lambda l: f"{l}/index.html")}'
             f'<meta property="og:title" content="PARABOLA Knowledgebase"><meta property="og:description" content="{esc(desc)}"><meta property="og:url" content="{HOST}/kb/{lang}/">'
             f'<meta property="og:image" content="{HOST}/assets/img/og-default.png">' + ld(site)
             + ('<link rel="stylesheet" href="/kb/pagefind/pagefind-ui.css">' if lang == "en" else ""))
    title = "Astrology Encyclopedia: Planets, Signs, Houses, Fixed Stars and Nakshatras | PARABOLA Knowledgebase" if lang == "en" else f"PARABOLA Knowledgebase · {NAMES[lang]}"
    return shell(lang, title, extra, body, parts)


def hub_page(lang, cat, arts, parts, date):
    """One page per category: an introduction and every article in it, for readers and for search engines."""
    e = said(lang); name = cat_names(lang)(cat); here = hub_path(lang, cat); link = HOST + url(here)
    intro = CAT_EN[cat][1] if lang == "en" and cat in CAT_EN else ""
    nav, trail = crumbs(lang, [("PARABOLA Knowledgebase", f"/kb/{lang}/"), (name, url(here))])
    body = (f'<header class="article-head"><div class="wrap">{nav}<h1>{e(name)}</h1><p class="lede">{esc(intro)}</p></div></header><div class="wrap prose"><ul class="kb-list">'
            + "".join(f'<li><a href="{url(page_path(lang, a["slug"]))}">{e(a["title"])}</a><span>{e(a.get("subtitle"))}</span></li>' for a in arts) + "</ul></div>")
    page = {"@type": "CollectionPage", "name": name, "url": link, "inLanguage": tag(lang), "dateModified": date, "publisher": ORG, "description": intro or name,
            "mainEntity": {"@type": "DefinedTermSet", "name": name, "url": link, "hasDefinedTerm": [
                {"@type": "DefinedTerm", "name": a["title"], "url": HOST + url(page_path(lang, a["slug"]))} for a in arts]}}
    desc = intro or f"{name}: {len(arts)} articles in the PARABOLA Knowledgebase."
    extra = (f'<meta name="description" content="{esc(desc)}"><link rel="canonical" href="{link}">{hreflangs(lambda l: hub_path(l, cat))}'
             f'<meta property="og:title" content="{esc(name)}"><meta property="og:description" content="{esc(desc)}"><meta property="og:url" content="{link}">'
             f'<meta property="og:image" content="{HOST}/assets/img/og-default.png">' + ld(page, trail))
    title = (f"{name}: {len(arts)} Articles in Astrology | PARABOLA Knowledgebase" if lang == "en" else f"{name} | PARABOLA")
    return here, shell(lang, title, extra, body, parts)


def markdown(a, date):
    """Plain Markdown of an English article, for LLM readers (linked from each page and from llms.txt)."""
    exp, out = a.get("expansion") or {}, [f"# {a['title']}", "", f"> {a.get('subtitle') or ''}", "", f"Category: {a['category']} · Updated {date} · Page: {HOST}{url(page_path('en', a['slug']))}", ""]
    for name, field in (("Study notes", "preparationNotes"), ("Astronomy", "astronomy"), ("Astrology", "astrology")):
        if a.get(field): out += [f"## {name}", "", a[field], ""]
    if a.get("scienceFacts"): out += ["## Key facts", ""] + [f"- **{f['label']}**: {f['value']}" for f in a["scienceFacts"]] + [""]
    facts = [f for f in a.get("factoids") or [] if not f.get("isUserContributed")]
    if facts: out += ["## Tradition notes", ""] + [f"- **{f['term']}** ({f['tradition']}): {f['text']}" for f in facts] + [""]
    if exp.get("inDepth"): out += ["## In depth", "", exp.get("disambiguation") or "", "", exp["inDepth"], ""]
    for t in exp.get("ambiguities") or []:
        out += [f"### {t.get('term', '')}", ""] + [f"- {m.get('traditionOrAuthor', '')}: {m.get('meaning', '')}" for m in t.get("meanings", [])] + [""]
    if exp.get("disagreements"):
        out += ["## Where practitioners disagree", ""] + [f"- **{d['question']}** {d['books'].rstrip('.')}" + (f" ({'; '.join(d['sources'])})" if d.get("sources") else "")
                                                         + f". {d['practitioners']}" for d in exp["disagreements"]] + [""]
    if (srcs := sources_of(a)): out += ["## Sources", ""] + [f"- {x}" for x in srcs] + [""]
    return "\n".join(out)


ABOUT = f"""<header class="article-head"><div class="wrap"><h1>How the PARABOLA Knowledgebase is written</h1></div></header><div class="wrap prose">
<p>The knowledgebase is the reference library inside PARABOLA, the free and open-source astrology software of the Department of the Unseen. It covers
the planets, signs, houses, aspects, fixed stars, lunar mansions, nakshatras, decans and the techniques of many traditions, with the astronomy behind each one.</p>
<h2>Sources</h2><p>Each article lists its sources. They are classical texts in translation, modern astrology books, and recorded lectures and
interviews with practising astrologers. Astronomical figures come from NASA and JPL data. Where traditions or authors disagree, the article says so
and names who holds which view, rather than choosing one. The modern books, podcasts and channels behind those citations are gathered, counted and linked on the <a href="/reading-list/">reading list &amp; channels</a> page.</p>
<h2>How articles are made</h2><p>Notes are taken from the sources, paraphrased rather than quoted, and assembled through painstaking cross-referencing, an obsession with podcasts, and a measure of crowdsourcing. Each article is then checked against the notes. Mistakes are still possible. Ideas from social media posts are credited to contemporary practitioners of the tradition, not to named people.</p>
<h2>What it is not</h2><p>Astrology is a cultural and symbolic practice, not a science, and nothing here is a prediction or a recommendation.
The financial astrology pages teach other people's techniques and are never financial or investment advice. The medical astrology pages are
history for personal study and never replace modern medicine.</p>
<h2>Corrections and reuse</h2><p>Report an error at <a href="{REPO}/issues">{REPO}/issues</a>. The text is published under the
<a href="https://www.apache.org/licenses/LICENSE-2.0">Apache License 2.0</a>; pictures, which are credited, are in the app.</p></div>"""


def build():
    if not INDEXNOW.exists(): INDEXNOW.write_text(secrets.token_hex(16) + "\n")   # public by design: it proves the site owns the pings
    if not BIN.exists(): sys.exit(f"Build the CLI first: cargo build --release --bin parabola  (looked for {BIN})")
    shutil.rmtree(OUT, ignore_errors=True)  # this script owns dist/kb and the llms files, and the site build now preserves them across its own rebuild; start them fresh here so a renamed article leaves no stale page
    for f in ("llms.txt", "llms-full.txt"): (DIST / f).unlink(missing_ok=True)
    subprocess.run(["node", "build.mjs"], cwd=SITE, check=True)       # the site's own build; it rebuilds dist/ around whatever the knowledgebase leaves in place
    parts, date, full, sitemaps = chrome(), updated(), [], {}
    summaries = json.loads(SUMMARIES.read_text()) if SUMMARIES.exists() else {}
    ENGLISH.update(x for a in articles("en") for x in strings(a)); ENGLISH.update(map(norm, labels("en").values())); ENGLISH.update(["PARABOLA Knowledgebase"] + [c[0] for c in CAT_EN.values()])
    for lang in LANGS:
        arts, L, names = articles(lang), labels(lang), cat_names(lang); titles = {a["slug"]: a["title"] for a in arts}; urls = sitemaps.setdefault(lang, [])
        assert not any(a["slug"].endswith("/index") for a in arts), "an article would replace a category page"
        for c, group_arts in group(arts).items():
            for i, a in enumerate(group_arts):
                near = lambda j: (group_arts[j]["slug"], group_arts[j]["title"]) if 0 <= j < len(group_arts) else None
                brief = (summaries.get(a["slug"]) or {}).get("summary") if lang == "en" else None  # shortcut: English only until the summaries are translated
                here, text = render(a, lang, L, titles, date, parts, names(c), near(i - 1), near(i + 1), brief)
                (OUT / here).parent.mkdir(parents=True, exist_ok=True); (OUT / here).write_text(text); urls.append(HOST + url(here))
                if lang == "en": md = markdown(a, date); (OUT / (here[:-5] + ".md")).write_text(md); full.append(md)
            here, text = hub_page(lang, c, group_arts, parts, date); (OUT / here).write_text(text); urls.append(HOST + url(here))
        (OUT / lang / "index.html").write_text(index_page(lang, arts, parts)); urls.append(f"{HOST}/kb/{lang}/")
        if lang == "en": home(arts)
        print(lang, len(arts), "articles")
    (OUT / "en/about.html").write_text(shell("en", "How the PARABOLA Knowledgebase is written · Department of the Unseen",
        f'<meta name="description" content="How the PARABOLA astrology knowledgebase is sourced, written, checked and corrected."><link rel="canonical" href="{HOST}/kb/en/about">', ABOUT, parts))
    (OUT / "en/changes.html").write_text(changes(parts)); sitemaps["en"] += [f"{HOST}/kb/en/about", f"{HOST}/kb/en/changes"] + guides(parts, date)
    (DIST / "llms-full.txt").write_text("# PARABOLA Knowledgebase (full text, English)\n\n" + "\n\n---\n\n".join(full) + "\n")
    en = articles("en"); cats = {}
    for a in en: cats.setdefault(a["category"], []).append(a)
    (DIST / "llms.txt").write_text(f"# Department of the Unseen: PARABOLA Knowledgebase\n\n> Reference articles on astrology and the astronomy behind it, from PARABOLA, "
        f"the free and open-source astrology software of the Department of the Unseen ({HOST}). Each article cites its sources and notes where traditions disagree. "
        f"Not predictions or advice.\n\nEvery article is also available in 14 other languages. Editorial policy: {HOST}/kb/en/about. Full text in one file: {HOST}/llms-full.txt. Updated {date}.\n\n"
        + "\n".join(f"## {c}\n\n" + "\n".join(f"- [{a['title']}]({HOST}/kb/{page_path('en', a['slug'])[:-5]}.md): {describe(a)}" for a in sorted(v, key=lambda a: a["title"])) + "\n"
                    for c, v in sorted(cats.items())))
    (OUT / "sitemaps").mkdir()  # one sitemap per language under an index, so Search Console reports each language apart
    for lang, urls in sitemaps.items():
        (OUT / f"sitemaps/{lang}.xml").write_text('<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' + "".join(f"<url><loc>{esc(u)}</loc><lastmod>{date}</lastmod></url>" for u in urls) + "</urlset>")
    (OUT / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?><sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'
                                     + "".join(f"<sitemap><loc>{HOST}/kb/sitemaps/{l}.xml</loc><lastmod>{date}</lastmod></sitemap>" for l in sitemaps) + "</sitemapindex>")
    subprocess.run(["npx", "--yes", "pagefind@1", "--site", str(DIST), "--glob", "kb/en/**/*.html", "--output-subdir", "kb/pagefind"], check=True, capture_output=True)
    missing = [n for n in ("pagefind.js", "pagefind-ui.js", "pagefind-ui.css", "pagefind-entry.json") if not (OUT / "pagefind" / n).exists()]
    if missing: sys.exit(f"The search index is incomplete, so nothing is published: {missing}")
    if "/kb/sitemap.xml" not in (DIST / "robots.txt").read_text():
        with open(DIST / "robots.txt", "a") as f: f.write(f"Sitemap: {HOST}/kb/sitemap.xml\n")
    if not re.search(r"^/kb\s", (DIST / "_redirects").read_text(), re.M):  # Cloudflare refuses the whole deploy over a repeated rule
        with open(DIST / "_redirects", "a") as f: f.write("/kb /kb/en/ 301\n")
    if "/kb/pagefind/*" not in (DIST / "_headers").read_text():
        with open(DIST / "_headers", "a") as f: f.write("\n/kb/*.md\n  Content-Type: text/markdown; charset=utf-8\n/kb/pagefind/*\n  Cache-Control: public, max-age=3600\n")


GUIDES = SITE / "content/kb/guides"  # written and checked by scripts/kb_guides.py
KINDS = {"how-to": ("guides", "How-To Guides", "Step-by-step guides to astrological techniques, summarized from the sources and cited claim by claim."),
         "explainer": ("explainers", "Traditions Compared", "Even-handed comparisons of astrological traditions and the choices they make."),
         "question": ("questions", "Questions and Answers", "Short, sourced answers to the questions people ask most about astrology.")}


def md_html(md, ids):
    """The small Markdown the writers are allowed (##, ###, lists, paragraphs, bold, italics) with [S#] citations as links."""
    def inline(t):
        t = esc(t)
        t = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", t); t = re.sub(r"\*(.+?)\*", r"<em>\1</em>", t)
        def group_(m):  # [S3][S12] -> one superscript "1, 4" with a link per source
            links = [f'<a href="#src-{n}" aria-label="source {ids[n]}">{ids[n]}</a>' for n in re.findall(r"S(\d+)", m[0]) if n in ids]
            return f"<sup>{', '.join(links)}</sup>" if links else ""
        return re.sub(r"(?:\[S\d+\])+", group_, t)
    out, lst = [], None
    for block in re.split(r"\n\s*\n", md.strip()):
        lines = [l.strip() for l in block.splitlines() if l.strip()]
        if not lines: continue
        if m := re.match(r"^(#{2,3})\s+(.*)", lines[0]):
            out.append(f"<h{len(m[1])}>{inline(m[2])}</h{len(m[1])}>"); lines = lines[1:]
            if not lines: continue
        if all(re.match(r"^(\d+\.|[-*])\s", l) for l in lines):
            tag_ = "ol" if lines[0][0].isdigit() else "ul"
            start = f' start="{lines[0].split(".")[0]}"' if tag_ == "ol" and not lines[0].startswith("1.") else ""  # numbered steps split by blank lines keep counting
            out.append(f"<{tag_}{start}>" + "".join(f"<li>{inline(re.sub(r'^(\d+\.|[-*])\s+', '', l))}</li>" for l in lines) + f"</{tag_}>")
        else: out.append(f"<p>{inline(' '.join(lines))}</p>")
    return "".join(out)


def guide_page(g, parts, date):
    folder, kind_name, _ = KINDS[g["kind"]]
    here = f"en/{folder}/{g['id']}.html"; link = HOST + url(here)
    used = list(dict.fromkeys(re.findall(r"\[S(\d+)\]", g["markdown"])))
    ids = {n: str(i + 1) for i, n in enumerate(used)}  # renumber the cited sources 1, 2, 3...
    by = {s["id"][1:]: s for s in g["sources"]}
    def cite(n):
        s = by[n]; who = f'{s["author"]}' + (f', <cite>{esc(s["title"])}</cite>' if s.get("title") else "") + (f' ({s["year"]})' if s.get("year") else "")
        book = buy(f'{s["author"]} — {s["title"]}') if s.get("title") and s.get("rights") != "public-domain" else ""
        return f'<li id="src-{n}">{who if s["author"] == "a modern author" else esc(s["author"]) + who[len(s["author"]):]} · {esc(s["tradition"].replace("-", " "))}{book}</li>'
    nav, trail = crumbs("en", [("PARABOLA Knowledgebase", "/kb/en/"), (kind_name, f"/kb/en/{folder}/"), (g["title"], url(here))])
    body_html = md_html(g["markdown"], ids)
    first = re.sub(r"<[^>]+>", "", body_html.split("</p>")[0]).strip()
    desc = first if len(first) <= 155 else first[:152].rsplit(" ", 1)[0] + "…"
    sources = '<h2>Sources</h2><ol class="kb-sources">' + "".join(cite(n) for n in used if n in by) + "</ol>"
    note = (f'<p class="kb-meta-links">Summarized from the sources above by an AI model and checked claim by claim against them by a second model; '
            f'unsupported claims were removed. <a href="/kb/en/about">How these pages are written</a>.</p>')
    app = (f'<div class="callout kb-app"><h2 class="mark">Try it in PARABOLA</h2><p>PARABOLA, the free and open-source astrology app, does this with your own chart, offline, '
           f'with illustrations.</p><p class="btn-row"><a class="btn btn--signal" href="/parabola/#download">Download PARABOLA</a><a class="btn" href="{REPO}">Source on GitHub</a></p></div>')
    citeblock = f'<section class="kb-cite"><h2 class="mark">Cite this page</h2><p>Department of the Unseen. “{esc(g["title"])}.” <cite>PARABOLA Knowledgebase</cite>, {g["date"]}. {link}</p></section>'
    body = (f'<article data-pagefind-body><header class="article-head"><div class="wrap">{nav}<h1>{esc(g["title"])}</h1></div></header>'
            f'<div class="wrap article-layout"><div class="article-body prose">{body_html}{sources}{note}{app}{citeblock}</div></div></article>')
    cites = [f'{by[n]["author"]}{", " + by[n]["title"] if by[n].get("title") else ""}{" (" + str(by[n]["year"]) + ")" if by[n].get("year") else ""}' for n in used if n in by]
    main = ({"@type": "FAQPage", "mainEntity": [{"@type": "Question", "name": g["title"], "acceptedAnswer": {"@type": "Answer", "text": first}}]} if g["kind"] == "question" else
            {"@type": "Article", "headline": g["title"][:110], "description": desc, "url": link, "datePublished": g["date"], "dateModified": g["date"], "author": ORG, "publisher": ORG,
             "inLanguage": "en", "isAccessibleForFree": True, "citation": cites, "image": f"{HOST}/assets/img/og-default.png"})
    extra = (f'<meta name="description" content="{esc(desc)}"><link rel="canonical" href="{link}"><meta property="og:type" content="article"><meta property="og:title" content="{esc(g["title"])}">'
             f'<meta property="og:description" content="{esc(desc)}"><meta property="og:url" content="{link}"><meta property="og:image" content="{HOST}/assets/img/og-default.png">' + ld(main, trail))
    return here, shell("en", f'{g["title"]} | PARABOLA Knowledgebase', extra, body, parts)


def guides(parts, date):
    """Publish every checked guide, explainer and question page, with one list page per kind. Held pages wait for a person."""
    ready = sorted((json.loads(f.read_text()) for f in GUIDES.glob("*.json")), key=lambda g: g["title"]) if GUIDES.exists() else []
    ready = [g for g in ready if g.get("status") == "ready"]
    urls = []
    for kind, (folder, name, intro) in KINDS.items():
        mine = [g for g in ready if g["kind"] == kind]
        if not mine: continue
        (OUT / "en" / folder).mkdir(parents=True, exist_ok=True)
        for g in mine:
            here, text = guide_page(g, parts, date); (OUT / here).write_text(text); urls.append(HOST + url(here))
        nav, trail = crumbs("en", [("PARABOLA Knowledgebase", "/kb/en/"), (name, f"/kb/en/{folder}/")])
        body = (f'<header class="article-head"><div class="wrap">{nav}<h1>{name}</h1><p class="lede">{intro}</p></div></header><div class="wrap prose"><ul>'
                + "".join(f'<li><a href="{url(f"en/{folder}/{g["id"]}.html")}">{esc(g["title"])}</a></li>' for g in mine) + "</ul></div>")
        (OUT / f"en/{folder}/index.html").write_text(shell("en", f"{name} | PARABOLA Knowledgebase", f'<meta name="description" content="{esc(intro)}"><link rel="canonical" href="{HOST}/kb/en/{folder}/">' + ld(trail), body, parts))
        urls.append(f"{HOST}/kb/en/{folder}/")
    return urls


def changes(parts):
    """What's new: the knowledgebase's own commit history, a dated record of what changed."""
    log = subprocess.run(["git", "log", "-40", "--format=%cs%x09%s", "--", "assets/knowledge", "crates/parabola-store/src/knowledge.rs", "flutter_ui/assets/l10n"],
                         cwd=ROOT, capture_output=True, text=True).stdout.splitlines()
    rows = "".join(f'<li><time datetime="{d}">{d}</time> {esc(m)}</li>' for d, m in (l.split("\t", 1) for l in log if "\t" in l))
    body = (f'<header class="article-head"><div class="wrap"><h1>What’s new in the Knowledgebase</h1><p class="lede">Every change to the articles is a public commit. '
            f'The latest are below; the full history is on <a href="{REPO}/commits">GitHub</a>.</p></div></header><div class="wrap prose"><ul class="kb-changes">{rows}</ul></div>')
    return shell("en", "What's New in the PARABOLA Knowledgebase", f'<meta name="description" content="Recent changes to the PARABOLA astrology knowledgebase."><link rel="canonical" href="{HOST}/kb/en/changes">', body, parts)


def home(arts):
    """Fill the homepage's knowledgebase section (src/index.html, <!-- kb:home -->) with the category cards."""
    page = DIST / "index.html"; html_ = page.read_text()
    if "<!-- kb:home -->" in html_: page.write_text(html_.replace("<!-- kb:home -->", featured("en", arts) + cards("en", group(arts), cat_names("en")), 1))


def check_budget():
    files = [p for p in DIST.rglob("*") if p.is_file()]
    big = [p for p in files if p.stat().st_size > MAX_BYTES]
    if len(files) > MAX_FILES or big: sys.exit(f"Over Cloudflare's free limits for static assets: {len(files)} files (keep under {MAX_FILES}), too big: {[str(p) for p in big]}")
    return len(files)


def digest():
    """A hash of every file the site serves, so a deploy happens only when something changed and IndexNow hears only about what did."""
    files = sorted(p for p in DIST.rglob("*") if p.is_file()) + [SITE / "wrangler.jsonc", SITE / "worker.js"]
    return {str(p.relative_to(SITE)): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}


def served(rel):
    """dist/kb/en/bodies/saturn.html -> https://deptoftheunseen.science/kb/en/bodies/saturn (pages only)."""
    if not rel.startswith("dist/") or not rel.endswith(".html") or rel.endswith("404.html"): return None
    return HOST + "/" + re.sub(r"(index)?\.html$", "", rel.removeprefix("dist/"))


PENDING = Path.home() / ".cache/parabola-kb-mirror/indexnow-pending.json"


def indexnow(changed):
    """Tell IndexNow search engines (Bing, which shares with Yandex, Seznam and Naver) which pages changed; Google reads the sitemaps.
    Pages Bing refuses (it takes only small batches until it has verified the key) wait in PENDING for the next run or --ping."""
    key, todo = INDEXNOW.read_text().strip(), list(dict.fromkeys((json.loads(PENDING.read_text()) if PENDING.exists() else []) + changed))
    left = []
    for i in range(0, len(todo), 10_000):
        batch = todo[i:i + 10_000]
        body = json.dumps({"host": HOST.removeprefix("https://"), "key": key, "keyLocation": f"{HOST}/indexnow.txt", "urlList": batch}).encode()
        req = urllib.request.Request("https://www.bing.com/indexnow", body, {"Content-Type": "application/json; charset=utf-8", "User-Agent": "parabola-kb-mirror"})
        try: print("IndexNow:", urllib.request.urlopen(req, timeout=60).status, len(batch), "pages")
        except Exception as e: left += batch; print(f"IndexNow refused {len(batch)} pages ({e}); kept for the next run or --ping")
    PENDING.parent.mkdir(parents=True, exist_ok=True); PENDING.write_text(json.dumps(left))


def deploy():
    state = Path.home() / ".cache/parabola-kb-mirror/last-deploy.json"; now = digest()
    before = json.loads(state.read_text()) if state.exists() else {}
    if before == now: return print("Site unchanged since the last deploy; nothing sent.")
    subprocess.run(["npx", "--yes", "wrangler", "deploy"], cwd=SITE, check=True)
    state.parent.mkdir(parents=True, exist_ok=True); state.write_text(json.dumps(now)); print("Deployed to", HOST + "/kb/en/")
    indexnow([u for rel, h in now.items() if before.get(rel) != h and (u := served(rel))])


def test():
    assert page_path("en", "kb://bodies/saturn") == "en/bodies/saturn.html" and url("en/bodies/saturn.html") == "/kb/en/bodies/saturn" and url("en/index.html") == "/kb/en/"
    assert page_path("ar", "kb://sabian/leo 15") == "ar/sabian/leo-15.html"
    parts = ("<meta charset=utf-8>", "<header></header>", "<footer></footer>")
    here, text = render({"slug": "kb://x/y", "category": "x", "title": "<b>", "subtitle": "", "astronomy": "a\n\nb", "relatedSlugs": ["kb://x/z"]}, "ar",
                        {k: k for k in LABELS}, {"kb://x/z": "Zed"}, "2026-01-01", parts)
    assert here == "ar/x/y.html" and "&lt;b&gt;" in text and "dir=rtl" in text and '<a href="/kb/ar/x/z">Zed</a>' in text and text.count("<p>") == 4
    assert 'hreflang="x-default"' in text and '"@type": "Article"' in text and 'data-nav="kb"' in text
    _, t2 = render({"slug": "kb://houses/1", "category": "houses", "title": "House I (1st) — Tanu", "astrology": "Signifies the body. " * 20,
                    "factoids": [{"term": "t", "tradition": "hellenistic", "text": "x"}], "sources": ["Demetra George — Ancient Astrology (2019)", "The Astrology Podcast, ep. 1"]}, "en",
                   {k: k for k in LABELS}, {}, "2026-01-01", parts, "The Twelve Houses", None, ("kb://houses/2", "House II"), "The first house is the body.")
    assert "<title>1st House in Astrology: Meaning and Traditions | PARABOLA Knowledgebase</title>" in t2 and "<img" not in t2
    assert 'content="The first house is the body."' in t2 and "In brief" in t2 and '"DefinedTerm"' in t2 and "Cite this page" in t2 and "/parabola/#download" in t2
    assert t2.count("Find this book") == 1 and 'href="/kb/en/traditions/hellenistic-and-medieval-methods">Hellenistic' in t2
    ENGLISH.add("Left in English"); _, t3 = render({"slug": "kb://x/y", "category": "x", "title": "Χ (♄ • Ψ)", "symbol": "♄", "subtitle": "Left in English.", "astronomy": "Ελληνικά"}, "el",
                                                  {k: k for k in LABELS}, {}, "2026-01-01", (parts[0], '<header class="site-header"></header>', parts[2]))
    assert '<span lang="en">Left in English.</span>' in t3 and '<header class="site-header" lang="en"' in t3 and "<p>Ελληνικά</p>" in t3 and "</span> Χ (Ψ)</h1>" in t3 and 'lang="en"><head' not in t3
    assert '"BreadcrumbList"' in t2 and '<a href="/kb/en/houses/">' in t2 and 'rel="next" href="/kb/en/houses/2"' in t2 and len(describe({"title": "", "astrology": "word " * 99})) <= 156
    assert served("dist/kb/en/bodies/saturn.html") == HOST + "/kb/en/bodies/saturn" and served("dist/kb/en/index.html") == HOST + "/kb/en/" and served("dist/x.css") is None
    assert seo_title({"title": "♈ Aries (Mesha)", "category": "signs"}, "en", "") .startswith("Aries Zodiac Sign:")
    md = markdown({"slug": "kb://x/y", "category": "x", "title": "T", "sources": ["S"]}, "2026-01-01"); assert md.startswith("# T") and "- S" in md
    dis = {"expansion": {"disagreements": [{"question": "How many rulers Taurus has", "books": "The books say: Venus alone rules Taurus.", "sources": ["A — B (1650)"],
                                            "practitioners": "Some modern practitioners disagree; in paraphrase, they state: the Moon co-rules it."}]}}
    _, t3 = render({"slug": "kb://signs/taurus", "category": "signs", "title": "Taurus", **dis}, "en", {k: k for k in LABELS}, {}, "2026-01-01", parts)
    assert "<strong>How many rulers Taurus has</strong> The books say: Venus alone rules Taurus (A — B (1650)). Some modern practitioners disagree" in t3, t3
    assert "Venus alone rules Taurus (A — B (1650)). Some modern" in markdown({"slug": "kb://signs/taurus", "category": "signs", "title": "Taurus", **dis}, "2026-01-01")
    f = featured("en", [{"slug": FEATURED[0], "category": "traditions", "title": "<Magi>", "symbol": "⭐", "subtitle": "s"}])
    assert "&lt;Magi&gt;" in f and 'aria-label="Featured"' in f and featured("en", []) == "", f
    print("ok")


if __name__ == "__main__":
    if "--test" in sys.argv: test(); sys.exit()
    if "--ping" in sys.argv: indexnow([]); sys.exit()
    build(); print(check_budget(), "files on the site, within the free tier")
    if "--no-deploy" not in sys.argv: deploy()
