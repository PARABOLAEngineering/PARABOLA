#!/usr/bin/env python3
"""Build clean, spec-compliant EPUB 3.0 (+ NCX) offline library assets for PARABOLA.

Sources are strictly pre-1929 verified public-domain digitizations from Project Gutenberg
and Internet Archive, plus existing local public-domain sources (excluding any modern
copyrighted scans).
"""

from __future__ import annotations

import datetime as dt
import gzip
import html
import os
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from dataclasses import dataclass
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
EBOOKS_DIR = ROOT_DIR / "flutter_ui" / "assets" / "ebooks"
CACHE_DIR = ROOT_DIR / "target" / "ebook_download_cache"

# Remove invalid XML 1.0 control characters while preserving tab, LF, CR.
_INVALID_XML_RE = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")

_CHAPTER_HEADING_RE = re.compile(
    r"^(?:"
    r"(?:BOOK|CHAPTER|CHAP\.|ADHYAYA|PART|SECTION|CONSIDERATION)\s+(?:[IVXLCDM0-9]+|[A-Z][a-z]+)\b.*"
    r"|[IVXLCDM]{1,6}\.\s+[A-Z].*"
    r"|(?:FIRST|SECOND|THIRD|FOURTH|FIFTH|SIXTH|SEVENTH|EIGHTH|NINTH|TENTH)\s+(?:BOOK|CHAPTER)\b.*"
    r")$",
    re.IGNORECASE,
)


@dataclass(frozen=True)
class BookSpec:
    book_id: str
    epub_filename: str
    title: str
    author: str
    original_year: str
    license: str
    edition_note: str
    source_url: str
    local_gz: str | None = None
    download_urls: tuple[str, ...] = ()
    start_marker_regex: str | None = None
    strip_gutenberg: bool = False


BOOKS: tuple[BookSpec, ...] = (
    BookSpec(
        book_id="ptolemy_tetrabiblos",
        epub_filename="ptolemy_tetrabiblos_ashmand_1822.epub",
        title="Tetrabiblos (Four Books on the Influence of the Stars)",
        author="Claudius Ptolemy (tr. J. M. Ashmand)",
        original_year="~150 CE (tr. 1822)",
        license="Public Domain (Expired Copyright, pre-1929)",
        edition_note="J. M. Ashmand 1822 translation (1900 reprint digitization); unedited historical source.",
        source_url="https://archive.org/details/ptolemystetrabib00ptol",
        local_gz="ptolemy_tetrabiblos_ashmand_1822.txt.gz",
        start_marker_regex=r"PTOLEMY.{0,5}S\s+TETRABIBLOS",
    ),
    BookSpec(
        book_id="lilly_christian_astrology",
        epub_filename="lilly_introduction_astrology_1852.epub",
        title="An Introduction to Astrology (Lilly & Zadkiel 1852 Edition)",
        author="William Lilly (ed. Zadkiel, 1852 Bohn Edition)",
        original_year="1647 / 1852",
        license="Public Domain (1852 H. G. Bohn London edition, Pre-1929 PD)",
        edition_note="Unrestricted 1852 Bohn Public Domain digitization from Harvard Library / Internet Archive (`anintroductiont00zadkgoog`), derived from Lilly's 1647 Christian Astrology.",
        source_url="https://archive.org/details/anintroductiont00zadkgoog",
        download_urls=(
            "https://archive.org/download/anintroductiont00zadkgoog/anintroductiont00zadkgoog_djvu.txt",
        ),
        start_marker_regex=r"AN\s+INTRODUCTION\s+TO\s+ASTROLOGY|INTRODUCTION\s+TO\s+ASTROLOGY",
    ),
    BookSpec(
        book_id="bonatti_anima_astrologiae",
        epub_filename="bonatti_lilly_anima_astrologiae_1676.epub",
        title="Anima Astrologiae (The Astrologer's Guide)",
        author="Guido Bonatti & Jerome Cardan (tr. Henry Coley / ed. William Lilly)",
        original_year="1676 (reprint 1886)",
        license="Public Domain (Published 1676 / 1886)",
        edition_note="1886 London edition compiled by William Clarke Serjeant from Lilly's 1676 edition.",
        source_url="https://archive.org/details/astrologersguide00lill",
        local_gz="bonatti_lilly_anima_astrologiae_1676.txt.gz",
        start_marker_regex=r"THE\s+ASTROLOGER.{0,5}S\s+GUIDE|ANIMA\s+ASTROLOGI",
    ),
    BookSpec(
        book_id="galileo_sidereus_nuncius",
        epub_filename="galileo_sidereus_nuncius_1610.epub",
        title="Sidereus Nuncius (The Sidereal Messenger)",
        author="Galileo Galilei (tr. Edward Stafford Carlos)",
        original_year="1610 (tr. 1880)",
        license="Public Domain (1610 / 1880)",
        edition_note="Project Gutenberg / Archive.org proofread English translation (Ebook #46036).",
        source_url="https://archive.org/details/thesiderealmesse46036gut",
        local_gz="galileo_sidereus_nuncius_1610.txt.gz",
        strip_gutenberg=True,
    ),
    BookSpec(
        book_id="sepharial_astrology_1920",
        epub_filename="sepharial_astrology_1920.epub",
        title="Astrology: How to Make and Read Your Own Horoscope",
        author="Sepharial (Walter Gorn Old)",
        original_year="~1913",
        license="Public Domain (Pre-1929 US PD)",
        edition_note="Project Gutenberg proofread plain text (Ebook #46963).",
        source_url="https://archive.org/details/astrologyhowtoma46963gut",
        local_gz="sepharial_astrology_1920.txt.gz",
        strip_gutenberg=True,
    ),
    # ── Foundational Jyotish & Sidereal Texts (Verified Archive.org Pre-1929 PD) ──
    BookSpec(
        book_id="surya_siddhanta_1860",
        epub_filename="surya_siddhanta_burgess_1860.epub",
        title="Surya-Siddhanta: A Text-Book of Hindu Astronomy",
        author="Rev. Ebenezer Burgess (Translator & Annotator)",
        original_year="c. 400 CE (tr. 1860)",
        license="Public Domain (1860 JAOS Vol. 6, Pre-1929 PD)",
        edition_note="Journal of the American Oriental Society Vol. 6 (1858–1860), digitized on Internet Archive (`jstor-592174` / `in.ernet.dli.2015.96668`).",
        source_url="https://archive.org/details/in.ernet.dli.2015.96668",
        download_urls=(
            "https://archive.org/download/jstor-592174/592174_djvu.txt",
            "https://archive.org/download/in.ernet.dli.2015.96668/2015.96668.Translation-Of-The-Surya-siddhanta_djvu.txt",
        ),
        start_marker_regex=r"SURYA-SIDDHANTA|S[UÛ]RYA-SIDDH[AÂ]NTA|TRANSLATION OF THE S",
    ),
    BookSpec(
        book_id="varahamihira_brihat_jataka_1885",
        epub_filename="varahamihira_brihat_jataka_1885.epub",
        title="The Brihat Jataka of Varaha Mihira",
        author="Varahamihira (tr. N. Chidambaram Iyer)",
        original_year="6th Century CE (tr. 1885 / 1905)",
        license="Public Domain (1885 / 1905 Madras Edition, Pre-1929 PD)",
        edition_note="N. Chidambaram Iyer's English translation of the classical Jyotish natal treatise (Internet Archive `brihatjataka00varaiala` / `b2488442x`).",
        source_url="https://archive.org/details/brihatjataka00varaiala",
        download_urls=(
            "https://archive.org/download/brihatjataka00varaiala/brihatjataka00varaiala_djvu.txt",
            "https://archive.org/download/b2488442x/b2488442x_djvu.txt",
        ),
        start_marker_regex=r"BRIHAT\s+JATAKA|CHAPTER\s+I\b",
    ),
    BookSpec(
        book_id="varahamihira_brihat_samhita_1884",
        epub_filename="varahamihira_brihat_samhita_1884.epub",
        title="The Brihat Samhita of Varaha Mihira",
        author="Varahamihira (tr. N. Chidambaram Iyer)",
        original_year="6th Century CE (tr. 1884)",
        license="Public Domain (1884 Madura Edition, Pre-1929 PD)",
        edition_note="N. Chidambaram Iyer 1884 English translation covering classical Indian astronomy, planetary motions, omens, eclipses, and horology (`bihatsahitvarah00iyergoog`).",
        source_url="https://archive.org/details/bihatsahitvarah00iyergoog",
        download_urls=(
            "https://archive.org/download/bihatsahitvarah00iyergoog/bihatsahitvarah00iyergoog_djvu.txt",
        ),
        start_marker_regex=r"BRIHAT\s+SAMHIT|B[RṚ]IHAT\s+SA[MṂ]HIT|CHAPTER\s+I\b",
    ),
    BookSpec(
        book_id="brennand_hindu_astronomy_1896",
        epub_filename="brennand_hindu_astronomy_1896.epub",
        title="Hindu Astronomy",
        author="W. Brennand",
        original_year="1896",
        license="Public Domain (London: Chas. Straker & Sons, 1896)",
        edition_note="1896 mathematical & historical exposition of Nakshatras, Siddhanta calendars, precession, and planetary epochs (`hinduastronomy00brenuoft`).",
        source_url="https://archive.org/details/hinduastronomy00brenuoft",
        download_urls=(
            "https://archive.org/download/hinduastronomy00brenuoft/hinduastronomy00brenuoft_djvu.txt",
        ),
        start_marker_regex=r"HINDU\s+ASTRONOMY",
    ),
    BookSpec(
        book_id="allen_star_names_1899",
        epub_filename="allen_star_names_1899.epub",
        title="Star-Names and Their Meanings",
        author="Richard Hinckley Allen",
        original_year="1899",
        license="Public Domain (New York: G. E. Stechert, 1899)",
        edition_note="Foundational sidereal star and asterism reference covering fixed star longitudes, zodiacal constellations, and Nakshatra / Lunar Mansion correspondences (`starnamesandthe00allegoog`).",
        source_url="https://archive.org/details/starnamesandthe00allegoog",
        download_urls=(
            "https://archive.org/download/starnamesandthe00allegoog/starnamesandthe00allegoog_djvu.txt",
        ),
        start_marker_regex=r"STAR-?NAMES\s+AND\s+THEIR\s+MEANINGS",
    ),
    BookSpec(
        book_id="newcomb_spherical_astronomy_1906",
        epub_filename="newcomb_spherical_astronomy_1906.epub",
        title="A Compendium of Spherical Astronomy",
        author="Simon Newcomb",
        original_year="1906",
        license="Public Domain (New York: Macmillan, 1906)",
        edition_note="Classical celestial mechanics reference detailing precession, nutation, sidereal time, obliquity of the ecliptic, and fixed-star catalog reduction (`compendiumofsphe00newcrich`).",
        source_url="https://archive.org/details/compendiumofsphe00newcrich",
        download_urls=(
            "https://archive.org/download/compendiumofsphe00newcrich/compendiumofsphe00newcrich_djvu.txt",
        ),
        start_marker_regex=r"COMPENDIUM\s+OF\s+SPHERICAL\s+ASTRONOMY",
    ),
)


def fetch_raw_text(spec: BookSpec) -> str:
    if spec.local_gz:
        local_path = EBOOKS_DIR / spec.local_gz
        if local_path.is_file():
            return gzip.decompress(local_path.read_bytes()).decode("utf-8", errors="replace")

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    cached = CACHE_DIR / f"{spec.book_id}.txt"
    if cached.is_file() and cached.stat().st_size > 10_000:
        return cached.read_text(encoding="utf-8", errors="replace")

    last_err: Exception | None = None
    for url in spec.download_urls:
        try:
            print(f"Downloading {spec.book_id} from {url} ...", flush=True)
            req = urllib.request.Request(
                url,
                headers={"User-Agent": "PARABOLA-Library-Builder/1.0 (+Apache-2.0)"},
            )
            with urllib.request.urlopen(req, timeout=60) as resp:
                raw_bytes = resp.read()
            text = raw_bytes.decode("utf-8", errors="replace")
            if len(text.strip()) < 10_000:
                raise ValueError(f"Downloaded text too short ({len(text)} bytes)")
            cached.write_text(text, encoding="utf-8")
            return text
        except Exception as exc:  # noqa: BLE001
            last_err = exc
            print(f"  WARN failed {url}: {exc}", file=sys.stderr)
    raise RuntimeError(f"Unable to load text for {spec.book_id}: {last_err}")


def clean_source_text(raw: str, spec: BookSpec) -> str:
    text = raw.replace("\r\n", "\n").replace("\r", "\n")
    text = _INVALID_XML_RE.sub("", text)

    if spec.strip_gutenberg:
        m_start = re.search(r"\*\*\*\s*START OF TH(?:IS|E) PROJECT GUTENBERG.*?\*\*\*", text, re.IGNORECASE)
        if m_start:
            text = text[m_start.end():]
        m_end = re.search(r"\*\*\*\s*END OF TH(?:IS|E) PROJECT GUTENBERG", text, re.IGNORECASE)
        if m_end:
            text = text[:m_end.start()]
    elif spec.start_marker_regex:
        # Restrict front-matter scan to first ~15 KB so OCR library stamps disappear without clipping main work.
        head = text[:16_000]
        m = re.search(spec.start_marker_regex, head, re.IGNORECASE)
        if m:
            line_start = text.rfind("\n", 0, m.start())
            text = text[line_start + 1 if line_start >= 0 else m.start():]

    # Rejoin end-of-line hyphenations common in Archive.org DjVu OCR
    text = re.sub(r"([A-Za-z]{2,})-\n([a-z]{2,})", r"\1\2", text)
    # Collapse excess blank lines
    text = re.sub(r"\n{4,}", "\n\n\n", text)
    return text.strip()


def reflow_paragraphs(text: str) -> list[tuple[str | None, str]]:
    """Convert raw OCR text into [(optional_heading, paragraph_text), ...] items."""
    blocks = re.split(r"\n\s*\n+", text)
    out: list[tuple[str | None, str]] = []
    for blk in blocks:
        lines = [ln.strip() for ln in blk.splitlines() if ln.strip()]
        if not lines:
            continue
        joined = re.sub(r"\s{2,}", " ", " ".join(lines)).strip()
        if not joined:
            continue
        # Skip pure page number artifacts
        if re.fullmatch(r"(?:[0-9]{1,4}|[ivxlcdm]{1,6}|—?\s*[0-9]{1,4}\s*—?)", joined, re.IGNORECASE):
            continue
        if len(lines) == 1 and len(lines[0]) <= 110 and _CHAPTER_HEADING_RE.match(lines[0]):
            out.append((lines[0], ""))
        else:
            out.append((None, joined))
    return out


def split_chapters(spec: BookSpec, items: list[tuple[str | None, str]]) -> list[tuple[str, list[str]]]:
    """Group reflowed items into balanced XHTML chapters for smooth EPUB reader performance."""
    max_chap_chars = 28_000
    min_split_chars = 6_000

    chapters: list[tuple[str, list[str]]] = []
    cur_title = "Part I"
    cur_paras: list[str] = []
    cur_len = 0

    def flush() -> None:
        nonlocal cur_paras, cur_len
        if cur_paras:
            chapters.append((cur_title, cur_paras))
            cur_paras = []
            cur_len = 0

    for heading, para in items:
        if heading is not None:
            if cur_len >= min_split_chars:
                flush()
                cur_title = heading[:90]
            else:
                cur_paras.append(f"__H2__{heading}")
            continue

        if cur_len >= max_chap_chars and cur_paras:
            flush()
            cur_title = f"Section {len(chapters) + 1}"

        cur_paras.append(para)
        cur_len += len(para)

    flush()
    if not chapters:
        chapters = [(spec.title, ["(Empty text)"])]
    return chapters


def render_xhtml(title: str, body_html: str) -> bytes:
    doc = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en" lang="en">
<head>
  <meta charset="UTF-8"/>
  <title>{html.escape(title)}</title>
  <link rel="stylesheet" type="text/css" href="style.css"/>
</head>
<body>
{body_html}
</body>
</html>
"""
    return doc.encode("utf-8")


def build_epub(spec: BookSpec, chapters: list[tuple[str, list[str]]], dest_path: Path) -> int:
    modified_utc = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    book_uuid = f"urn:parabola:pd-library:{spec.book_id}"
    total_chars = 0

    css_bytes = (
        b"body { font-family: Georgia, 'Times New Roman', serif; line-height: 1.62; margin: 1.2em auto; max-width: 42em; padding: 0 0.8em; }\n"
        b"h1, h2, h3 { font-family: system-ui, -apple-system, sans-serif; line-height: 1.25; }\n"
        b"h1 { font-size: 1.45em; border-bottom: 1px solid #8884; padding-bottom: 0.35em; }\n"
        b"h2 { font-size: 1.15em; margin-top: 1.4em; }\n"
        b"p { margin: 0 0 0.9em 0; text-align: justify; }\n"
        b".meta { background: #8882; border-radius: 8px; padding: 0.9em 1.1em; margin: 1em 0; font-size: 0.92em; }\n"
        b".meta dt { font-weight: bold; margin-top: 0.45em; }\n"
        b".meta dd { margin: 0.15em 0 0 0; }\n"
    )

    titlepage_body = f"""
<section epub:type="titlepage">
  <h1>{html.escape(spec.title)}</h1>
  <p><strong>Author / Translator:</strong> {html.escape(spec.author)}</p>
  <dl class="meta">
    <dt>Historical Date</dt><dd>{html.escape(spec.original_year)}</dd>
    <dt>License / Copyright Status</dt><dd>{html.escape(spec.license)}</dd>
    <dt>Edition &amp; Provenance</dt><dd>{html.escape(spec.edition_note)}</dd>
    <dt>Archival Source URL</dt><dd><a href="{html.escape(spec.source_url)}">{html.escape(spec.source_url)}</a></dd>
  </dl>
</section>
"""

    chapter_files: list[tuple[str, str, bytes]] = []
    for idx, (ctitle, paras) in enumerate(chapters, start=1):
        fname = f"chap_{idx:03d}.xhtml"
        parts = [f'<section epub:type="chapter"><h1>{html.escape(ctitle)}</h1>']
        total_chars += len(ctitle) + 2
        for p in paras:
            if p.startswith("__H2__"):
                sub = p[6:]
                parts.append(f"<h2>{html.escape(sub)}</h2>")
                total_chars += len(sub) + 2
            else:
                parts.append(f"<p>{html.escape(p)}</p>")
                total_chars += len(p) + 2
        parts.append("</section>")
        chapter_files.append((fname, ctitle, render_xhtml(ctitle, "\n".join(parts))))

    nav_items = ['<li><a href="titlepage.xhtml">Title &amp; Provenance</a></li>']
    for fname, ctitle, _ in chapter_files:
        nav_items.append(f'<li><a href="{fname}">{html.escape(ctitle)}</a></li>')

    nav_xhtml = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en" lang="en">
<head>
  <meta charset="UTF-8"/>
  <title>Contents — {html.escape(spec.title)}</title>
  <link rel="stylesheet" type="text/css" href="style.css"/>
</head>
<body>
  <nav epub:type="toc" id="toc">
    <h1>Contents</h1>
    <ol>
      {' '.join(nav_items)}
    </ol>
  </nav>
</body>
</html>
""".encode("utf-8")

    nav_points = [
        f"""    <navPoint id="np-title" playOrder="1">
      <navLabel><text>Title &amp; Provenance</text></navLabel>
      <content src="titlepage.xhtml"/>
    </navPoint>"""
    ]
    for order, (fname, ctitle, _) in enumerate(chapter_files, start=2):
        nav_points.append(
            f"""    <navPoint id="np-{order}" playOrder="{order}">
      <navLabel><text>{html.escape(ctitle)}</text></navLabel>
      <content src="{fname}"/>
    </navPoint>"""
        )

    toc_ncx = f"""<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head>
    <meta name="dtb:uid" content="{html.escape(book_uuid)}"/>
    <meta name="dtb:depth" content="1"/>
    <meta name="dtb:totalPageCount" content="0"/>
    <meta name="dtb:maxPageNumber" content="0"/>
  </head>
  <docTitle><text>{html.escape(spec.title)}</text></docTitle>
  <navMap>
{chr(10).join(nav_points)}
  </navMap>
</ncx>
""".encode("utf-8")

    manifest_items = [
        '    <item id="css" href="style.css" media-type="text/css"/>',
        '    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
        '    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
        '    <item id="titlepage" href="titlepage.xhtml" media-type="application/xhtml+xml"/>',
    ]
    spine_items = ['    <itemref idref="titlepage"/>']
    for i, (fname, _, _) in enumerate(chapter_files, start=1):
        cid = f"chap{i:03d}"
        manifest_items.append(
            f'    <item id="{cid}" href="{fname}" media-type="application/xhtml+xml"/>'
        )
        spine_items.append(f'    <itemref idref="{cid}"/>')

    content_opf = f"""<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="3.0" xml:lang="en">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="bookid">{html.escape(book_uuid)}</dc:identifier>
    <dc:title>{html.escape(spec.title)}</dc:title>
    <dc:creator>{html.escape(spec.author)}</dc:creator>
    <dc:language>en</dc:language>
    <dc:rights>{html.escape(spec.license)}</dc:rights>
    <dc:source>{html.escape(spec.source_url)}</dc:source>
    <meta property="dcterms:modified">{modified_utc}</meta>
  </metadata>
  <manifest>
{chr(10).join(manifest_items)}
  </manifest>
  <spine toc="ncx">
{chr(10).join(spine_items)}
  </spine>
</package>
""".encode("utf-8")

    container_xml = (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n'
        '  <rootfiles>\n'
        '    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>\n'
        '  </rootfiles>\n'
        '</container>\n'
    ).encode("utf-8")

    dest_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = dest_path.with_suffix(".epub.tmp")
    with zipfile.ZipFile(tmp_path, "w") as zf:
        # EPUB OCF mandates uncompressed `mimetype` as the first archive entry.
        zf.writestr("mimetype", b"application/epub+zip", compress_type=zipfile.ZIP_STORED)
        zf.writestr("META-INF/container.xml", container_xml, compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr("OEBPS/style.css", css_bytes, compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr("OEBPS/content.opf", content_opf, compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr("OEBPS/nav.xhtml", nav_xhtml, compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr("OEBPS/toc.ncx", toc_ncx, compress_type=zipfile.ZIP_DEFLATED)
        zf.writestr(
            "OEBPS/titlepage.xhtml",
            render_xhtml(spec.title, titlepage_body),
            compress_type=zipfile.ZIP_DEFLATED,
        )
        for fname, _, data in chapter_files:
            zf.writestr(f"OEBPS/{fname}", data, compress_type=zipfile.ZIP_DEFLATED)

    os.replace(tmp_path, dest_path)
    return total_chars


def validate_epub(epub_path: Path) -> None:
    with zipfile.ZipFile(epub_path, "r") as zf:
        bad = zf.testzip()
        if bad is not None:
            raise ValueError(f"{epub_path.name}: corrupt ZIP entry {bad}")
        infos = zf.infolist()
        if not infos or infos[0].filename != "mimetype":
            raise ValueError(f"{epub_path.name}: mimetype must be first entry")
        if infos[0].compress_type != zipfile.ZIP_STORED:
            raise ValueError(f"{epub_path.name}: mimetype must use ZIP_STORED")
        if zf.read("mimetype") != b"application/epub+zip":
            raise ValueError(f"{epub_path.name}: wrong mimetype bytes")

        for info in infos:
            if info.filename.endswith((".xml", ".opf", ".ncx", ".xhtml")):
                ET.fromstring(zf.read(info.filename))


def main() -> None:
    total_epub_bytes = 0
    print(f"Building {len(BOOKS)} public-domain EPUB 3 volumes in {EBOOKS_DIR} ...\n")
    for spec in BOOKS:
        raw = fetch_raw_text(spec)
        cleaned = clean_source_text(raw, spec)
        items = reflow_paragraphs(cleaned)
        chapters = split_chapters(spec, items)
        dest = EBOOKS_DIR / spec.epub_filename
        chars = build_epub(spec, chapters, dest)
        validate_epub(dest)
        sz = dest.stat().st_size
        total_epub_bytes += sz
        print(
            f"  [OK] {spec.book_id:<36} | {spec.epub_filename:<42} | "
            f"{len(chapters):>3} chaps | {chars:>8} chars | {sz // 1024:>4} KB"
        )
    print(f"\nTotal 11 EPUB size: {total_epub_bytes / (1024 * 1024):.2f} MB ({total_epub_bytes} bytes)")


if __name__ == "__main__":
    main()
