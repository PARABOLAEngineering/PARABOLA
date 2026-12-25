#!/usr/bin/env python3
"""Build localized PARABOLA knowledgebase packs and welcome strings.

The English knowledgebase is canonical. This script translates the curated
`assets/knowledge/kb_expansions.json` notes (and the article fields for the
procedurally generated decan / nakshatra / sign / house articles) into every
non-English UI language, and adds the first-install welcome copy to the ARB
files.

It is resumable: each API response is cached by language + source hash under
`build/kb_translation_cache/`. Re-running only translates what changed.

Usage:
  scripts/build_kb_translations.py --languages es,fr
  scripts/build_kb_translations.py --only-kb
  scripts/build_kb_translations.py --only-kb --changed-since origin/DECLASSIFIED --batch-size 1
  scripts/build_kb_translations.py --only-welcome
  scripts/build_kb_translations.py --force
"""
from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import random
import re
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
KB_DIR = ROOT / "flutter_ui" / "assets" / "l10n"
ARB_DIR = ROOT / "flutter_ui" / "lib" / "l10n"
EXPANSIONS = ROOT / "assets" / "knowledge" / "kb_expansions.json"
CACHE_DIR = ROOT / "build" / "kb_translation_cache"
SOURCE_CACHE = ROOT / "build" / "kb_en_articles.json"
PROMPT_VERSION = "kb-i18n-2026-12-06-v1"

LANG_NAMES = {
    "es": "Spanish",
    "fr": "French",
    "ja": "Japanese",
    "el": "Greek",
    "ru": "Russian",
    "ar": "Arabic",
    "pt_BR": "Brazilian Portuguese",
    "pt": "Portuguese",
    "hi": "Hindi",
    "bn": "Bengali",
    "mr": "Marathi",
    "ta": "Tamil",
    "zh": "Simplified Chinese",
    "zh_Hans": "Simplified Chinese",
    "zh_Hant": "Traditional Chinese",
    "ko": "Korean",
}

WELCOME_KEYS = [
    "welcomeSkip",
    "welcomeNext",
    "welcomeBegin",
    "welcomePage1Title",
    "welcomePage1Body",
    "welcomePage2Title",
    "welcomePage2Body",
    "welcomePage3Title",
    "welcomePage3Body",
    "welcomePage4Title",
    "welcomePage4Body",
    "welcomePage5Title",
    "welcomePage5Body",
    "welcomePage6Title",
    "welcomePage6Body",
]

_print_lock = threading.Lock()
_api_lock = threading.BoundedSemaphore(int(os.environ.get("KB_I18N_WORKERS", "6")))
# Each batch merges into its language pack; without a lock two finished batches
# would read-modify-write the same JSON and silently drop one another's entries.
_merge_lock = threading.Lock()


def log(msg: str) -> None:
    with _print_lock:
        print(msg, flush=True)


def api_key() -> str:
    key = os.environ.get("DEEPSEEK_API_KEY", "").strip()
    if key:
        return key
    for cfg in (
        Path.home() / ".config" / "opencode" / "opencode.json",
        Path.home() / ".config" / "opencode" / "opencode.json.bak-before-lumi",
    ):
        try:
            data = json.loads(cfg.read_text())
            key = (
                data.get("provider", {})
                .get("deepseek-coding-plan", {})
                .get("options", {})
                .get("apiKey", "")
            )
            if key:
                return key
        except Exception:
            pass
    raise SystemExit(
        "No DeepSeek API key. Set DEEPSEEK_API_KEY or configure OpenCode's provider."
    )


def nvidia_key() -> str:
    env = Path.home() / ".config" / "nvidia" / "agent.env"
    if env.is_file():
        for raw in env.read_text().splitlines():
            line = raw.strip()
            if line.startswith("export "):
                line = line[7:].strip()
            name, sep, value = line.partition("=")
            if sep != "=" or name.strip() != "NVIDIA_API_KEY":
                continue
            value = value.strip()
            if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                value = value[1:-1]
            if value:
                return value
    text = (Path.home() / ".config" / "opencode" / "opencode.json").read_text()
    m = re.search(r'"nvidia"[\s\S]*?"apiKey"\s*:\s*"([^"]+)"', text)
    if not m:
        raise SystemExit("No NVIDIA key in ~/.config/nvidia/agent.env or OpenCode's config.")
    return m.group(1)


def call_api(messages: list[dict[str, str]], max_tokens: int, model: str, temperature: float = 0.15) -> str:
    nvidia = model.startswith("nvidia/")  # Nemotron on NVIDIA's API; thinking off, or it spends the budget reasoning
    relay = model == "relay"  # ai-relay on this computer picks a free model for each request
    key = "local" if relay else nvidia_key() if nvidia else api_key()
    payload = {
        "model": model,
        "messages": ([{"role": "system", "content": "/no_think"}] if nvidia else []) + messages,
        "temperature": temperature,
        "max_tokens": max_tokens,
        **({"chat_template_kwargs": {"enable_thinking": False}} if nvidia else {"reasoning_effort": "none"}),
    }
    last_err: Exception | None = None
    for attempt in range(120 if nvidia else 12):
        # Fresh Request each try: urllib mutates the one it sends, so a timed-out call cannot be retried.
        req = urllib.request.Request(
            "http://127.0.0.1:8095/translate/v1/chat/completions" if relay else
            "https://integrate.api.nvidia.com/v1/chat/completions" if nvidia else "https://api.deepseekv4pro.com/v1/chat/completions",
            data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
            headers={
                "Authorization": f"Bearer {key}",
                "Content-Type": "application/json",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=2400 if relay else 900) as resp:
                data = json.load(resp)
            return data["choices"][0]["message"]["content"]
        except urllib.error.HTTPError as exc:
            last_err = exc
            body = ""
            try:
                body = exc.read().decode("utf-8", "replace")[:500]
            except Exception:
                pass
            if nvidia and exc.code == 429:   # its free pool refuses at random when busy: ask again steadily, long waits only waste openings
                time.sleep(random.uniform(15, 25))
                continue
            if exc.code in (429, 500, 502, 503, 504):
                # A spent 5-hour allowance says how long to wait; otherwise back off.
                hint = exc.headers.get("Retry-After") or ""
                time.sleep(int(hint) + 30 if hint.isdigit() else min(300, (15 if exc.code == 429 else 1) * 2 ** attempt))
                continue
            raise RuntimeError(f"HTTP {exc.code}: {body}") from exc
        except Exception as exc:  # network hiccup
            last_err = exc
            time.sleep(min(60, 2 ** attempt + 1))
    raise RuntimeError(f"translation request failed: {last_err}")


def extract_json(text: str) -> Any:
    text = text.strip()
    text = re.sub(r"^```(?:json)?\s*", "", text, flags=re.I)
    text = re.sub(r"\s*```$", "", text)
    text = re.sub(r'\\(\\|["/bfnrt]|u[0-9a-fA-F]{4})|\\', lambda m: m[0] if m[1] else "", text)  # a stray backslash breaks the JSON
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        start = text.find("{")
        end = text.rfind("}")
        if start >= 0 and end > start:
            return json.loads(text[start : end + 1])
        start = text.find("[")
        end = text.rfind("]")
        if start >= 0 and end > start:
            return json.loads(text[start : end + 1])
        raise


def source_articles(force: bool) -> dict[str, dict[str, Any]]:
    if SOURCE_CACHE.exists() and not force:
        try:
            return json.loads(SOURCE_CACHE.read_text())
        except Exception:
            pass
    binary = ROOT / "target" / "debug" / "parabola"
    if not binary.exists():
        binary = ROOT / "target" / "release" / "parabola"
    if binary.exists():
        import subprocess

        raw = subprocess.check_output(
            [str(binary), "kb", "list", "--json"], text=True
        )
        articles = json.loads(raw)
    else:
        import subprocess

        raw = subprocess.check_output(
            ["cargo", "run", "--quiet", "--bin", "parabola", "--", "kb", "list", "--json"],
            cwd=ROOT,
            text=True,
        )
        articles = json.loads(raw)
    by_slug = {a["slug"]: a for a in articles if isinstance(a, dict) and a.get("slug")}
    SOURCE_CACHE.parent.mkdir(parents=True, exist_ok=True)
    SOURCE_CACHE.write_text(json.dumps(by_slug, ensure_ascii=False, indent=2))
    return by_slug


def glossary(lang: str) -> str:
    """The app's own planet and sign names, so an article never says "Mercury" in Latin sound-alikes."""
    path = ARB_DIR / f"app_{lang}.arb"
    if not path.exists():
        return ""
    en, tr = json.loads((ARB_DIR / "app_en.arb").read_text()), json.loads(path.read_text())
    return "; ".join(f"{en[k]} = {tr[k]}" for k in en if re.match(r"astro(Body|Sign)[A-Z]", k) and tr.get(k))


def untranslated(src: str, dst: str) -> bool:
    """Did the model hand the English back? Long articles sometimes come back as they were."""
    paras = [p.strip() for p in src.split("\n\n") if len(p.strip()) > 80]
    return bool(paras) and sum(p in dst for p in paras) > len(paras) * 0.2


def missing_names(names: str, src: str, dst: str) -> str:
    """Planet and sign names used 4+ times in the English whose local name never appears in the translation."""
    pairs = (p.split(" = ", 1) for p in names.split("; ") if " = " in p)
    return "; ".join(f"{en} = {tr}" for en, tr in pairs
                     if len(re.findall(rf"\b{re.escape(en)}\b", src)) >= 4 and tr.casefold() not in dst.casefold())


def translation_prompt(language: str, names: str = "") -> str:
    return (
        f"You are a precise literary and technical translator for PARABOLA, an astrology application. "
        f"Translate the JSON payload from English into {language}.\n"
        "Rules:\n"
        "- Preserve every slug, key name, array order, paragraph break, number, degree, glyph, "
        "date, book title, author name and tradition name.\n"
        "- Use the standard astrology vocabulary of the target language. If no settled local term "
        "exists, give a short local rendering and keep the English term in parentheses on first use.\n"
        "- Translate meaning-bearing prose only. Never add commentary, headings, or extra items.\n"
        "- The input is a JSON object {\"items\": [...]}. Return exactly one JSON object "
        "{\"items\": [...]} with the same number of items, the same order and the same keys. "
        "No markdown fences and no prose outside the JSON."
        + (f"\n- Always use these names, inflected as the grammar needs: {names}." if names else "")
    )


def cache_path(lang: str, items: list[dict[str, Any]]) -> Path:
    payload = json.dumps({"items": items}, ensure_ascii=False, sort_keys=True)
    digest = hashlib.sha256((PROMPT_VERSION + "|" + lang + "|" + payload).encode("utf-8")).hexdigest()
    return CACHE_DIR / f"{lang}-{digest}.json"


def split_item(item: dict[str, Any], limit: int = 3500) -> list[dict[str, Any]]:
    """A long article in pieces of whole paragraphs: in one go the model drops paragraphs or hands back the English."""
    chunks: list[str] = []
    for para in str(item.get("inDepth", "")).split("\n\n"):
        if chunks and len(chunks[-1]) + len(para) <= limit:
            chunks[-1] += "\n\n" + para
        else:
            chunks.append(para)
    return [{**item, "inDepth": chunks[0]}] + [{"slug": item["slug"], "inDepth": c} for c in chunks[1:]]


def translate_items(lang: str, items: list[dict[str, Any]], model: str, force: bool) -> list[dict[str, Any]]:
    def call(part):
        # Indic scripts need up to about two tokens per English character.
        return translate_batch(lang, part, model=model, force=force,
                               max_tokens=min(64000, max(6000, 2 * len(json.dumps(part, ensure_ascii=False)))))

    if len(items) > 1 or (cache_path(lang, items).exists() and not force):
        return call(items)
    parts = [call([piece])[0] for piece in split_item(items[0])]
    return [{**parts[0], "inDepth": "\n\n".join(str(x.get("inDepth", "")).strip() for x in parts)}]


def translate_batch(
    lang: str,
    items: list[dict[str, Any]],
    model: str,
    force: bool,
    max_tokens: int,
) -> list[dict[str, Any]]:
    cache = cache_path(lang, items)
    if cache.exists() and not force:
        try:
            return json.loads(cache.read_text())["items"]
        except Exception:
            pass

    names = glossary(lang)
    prompt = translation_prompt(LANG_NAMES.get(lang, lang), names)
    text, wrong, english = None, "", False
    for attempt in range(3):
        with _api_lock:
            text = call_api(
                [
                    {"role": "system", "content": prompt},
                    {
                        "role": "user",
                        "content": json.dumps({"items": items}, ensure_ascii=False)
                        + (f"\n\nYour last translation used wrong names. Write exactly: {wrong}. Never spell the English word in local letters." if wrong else "")
                        + (f"\n\nYour last answer was still in English. Write every sentence in {LANG_NAMES.get(lang, lang)}." if english else ""),
                    },
                ],
                max_tokens=max_tokens,
                model=model,
                temperature=0.15 + 0.2 * attempt,  # the same question gets the same broken answer
            )
        try:
            parsed = extract_json(text)
            out = parsed.get("items") if isinstance(parsed, dict) else parsed
            if isinstance(out, list) and len(out) == len(items):
                # Structural validation: slugs and text-bearing keys must exist.
                for src, dst in zip(items, out):
                    if not isinstance(dst, dict) or dst.get("slug") != src.get("slug"):
                        raise ValueError("slug/order mismatch")
                    for key in ("disambiguation", "inDepth", "title", "subtitle",
                                "astronomy", "astrology", "preparationNotes"):
                        if src.get(key) and not str(dst.get(key, "")).strip():
                            raise ValueError(f"empty {key} for {src.get('slug')}")
                    # Long articles tend to come back condensed: every paragraph must survive.
                    want, got = (len(str(x.get("inDepth", "")).split("\n\n")) for x in (src, dst))
                    if want != got:
                        raise ValueError(f"{got} of {want} paragraphs for {src.get('slug')}")
                    english = untranslated(str(src.get("inDepth", "")), str(dst.get("inDepth", "")))
                    if english:
                        raise ValueError(f"{src.get('slug')} is still in English")
                    src_amb = src.get("ambiguities") or []
                    dst_amb = dst.get("ambiguities") or []
                    if len(src_amb) != len(dst_amb):
                        raise ValueError("ambiguity count mismatch")
                    for sa, da in zip(src_amb, dst_amb):
                        if len(sa.get("meanings") or []) != len(da.get("meanings") or []):
                            raise ValueError("ambiguity meaning count mismatch")
                wrong = missing_names(names, json.dumps(items, ensure_ascii=False), json.dumps(out, ensure_ascii=False))
                if wrong and attempt < 2:
                    continue
                if wrong:  # inflection can hide a name, so after two corrections a person decides
                    log(f"CHECK NAMES {lang} {items[0].get('slug')}: {wrong}")
                CACHE_DIR.mkdir(parents=True, exist_ok=True)
                cache.write_text(
                    json.dumps({"items": out}, ensure_ascii=False, indent=2)
                )
                return out
        except Exception as exc:
            if attempt == 2:
                raise RuntimeError(
                    f"{lang}: translation validation failed: {exc}\n{(text or '')[:800]}"
                ) from exc
            time.sleep(1.5 * (attempt + 1))
    raise RuntimeError("unreachable")


def kb_items(
    expansions: dict[str, Any],
    articles: dict[str, Any],
    pack: dict[str, Any],
) -> list[dict[str, Any]]:
    existing = pack.get("articles") or {}
    items = []
    for slug, exp in expansions.items():
        # shortcut: disagreements stay English; translate them here once they settle.
        if not (exp.get("disambiguation") or exp.get("inDepth") or exp.get("ambiguities")):
            continue
        item: dict[str, Any] = {
            "slug": slug,
            "disambiguation": exp.get("disambiguation", ""),
            "inDepth": exp.get("inDepth", ""),
            "ambiguities": [
                {
                    "term": a.get("term", ""),
                    "meanings": [
                        {
                            "traditionOrAuthor": m.get("traditionOrAuthor", ""),
                            "meaning": m.get("meaning", ""),
                        }
                        for m in (a.get("meanings") or [])
                    ],
                }
                for a in (exp.get("ambiguities") or [])
            ],
        }
        if slug not in existing and slug in articles:
            art = articles[slug]
            for key in ("title", "subtitle", "astronomy", "astrology", "preparationNotes"):
                if art.get(key):
                    item[key] = art[key]
        items.append(item)
    return items


def chunked(seq: list[Any], size: int):
    for i in range(0, len(seq), size):
        yield seq[i : i + size]


def translate_kb(
    languages: list[str],
    model: str,
    batch_size: int,
    force: bool,
    changed_since: str = "",
) -> None:
    expansions = json.loads(EXPANSIONS.read_text())
    if changed_since:
        old = json.loads(subprocess.check_output(
            ["git", "show", f"{changed_since}:{EXPANSIONS.relative_to(ROOT)}"], cwd=ROOT))
        expansions = {slug: e for slug, e in expansions.items() if e != old.get(slug)}
        log(f"KB: {len(expansions)} article(s) changed since {changed_since}")
    articles = source_articles(force)
    tasks = []
    for lang in languages:
        pack_path = KB_DIR / f"kb_{lang}.json"
        if not pack_path.exists():
            log(f"skip {lang}: {pack_path.name} missing")
            continue
        pack = json.loads(pack_path.read_text())
        items = kb_items(expansions, articles, pack)
        for batch in chunked(items, batch_size):
            tasks.append((lang, batch))
    log(f"KB: {len(tasks)} batches across {len(languages)} language(s)")

    def run(task):
        lang, batch = task
        return lang, batch, translate_items(lang, batch, model, force)

    completed = 0
    failed: list[tuple[str, list[dict[str, Any]]]] = []
    with concurrent.futures.ThreadPoolExecutor(
        max_workers=int(os.environ.get("KB_I18N_WORKERS", "6"))
    ) as pool:
        futures = {pool.submit(run, task): task for task in tasks}
        for fut in concurrent.futures.as_completed(futures):
            task = futures[fut]
            try:
                lang, batch, out = fut.result()
            except Exception as exc:
                failed.append(task)
                log(f"KB FAILED {task[0]} ({len(task[1])} items): {exc}")
                continue
            completed += 1
            log(f"KB {completed}/{len(tasks)}: {lang} {len(batch)} item(s)")
            with _merge_lock:
                merge_kb(lang, out)

    if failed:
        log(f"Retrying {len(failed)} failed batch(es) sequentially...")
        still_failed = []
        for task in failed:
            try:
                lang, batch, out = run(task)
            except Exception as exc:
                still_failed.append(task)
                log(f"KB RETRY FAILED {lang}: {exc}")
                continue
            with _merge_lock:
                merge_kb(lang, out)
        if still_failed:
            raise SystemExit(
                f"{len(still_failed)} translation batch(es) failed; rerun to retry "
                "(successful batches are cached)."
            )

    log("KB translations written.")


def merge_kb(lang: str, items: list[dict[str, Any]]) -> None:
    pack_path = KB_DIR / f"kb_{lang}.json"
    pack = json.loads(pack_path.read_text())
    exp_path = EXPANSIONS.parent / "expansions_i18n" / f"{lang}.json"
    expansions = json.loads(exp_path.read_text()) if exp_path.exists() else {}
    articles = pack.setdefault("articles", {})
    for item in items:
        slug = item["slug"]
        expansions[slug] = {
            "disambiguation": item.get("disambiguation", ""),
            "inDepth": item.get("inDepth", ""),
            "ambiguities": item.get("ambiguities", []),
        }
        if any(item.get(k) for k in ("title", "subtitle", "astronomy", "astrology", "preparationNotes")):
            entry = articles.setdefault(slug, {})
            for key in ("title", "subtitle", "astronomy", "astrology", "preparationNotes"):
                if item.get(key):
                    entry[key] = item[key]
    for path, data, indent in ((pack_path, pack, 2), (exp_path, expansions, 1)):
        tmp = path.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(data, ensure_ascii=False, indent=indent) + "\n")
        tmp.replace(path)


def translate_welcome(languages: list[str], model: str, force: bool) -> None:
    en_path = ARB_DIR / "app_en.arb"
    en = json.loads(en_path.read_text())
    source = {k: en[k] for k in WELCOME_KEYS if k in en}
    missing = [k for k in WELCOME_KEYS if k not in source]
    if missing:
        raise SystemExit(f"app_en.arb is missing welcome keys: {missing}")

    write_lock = threading.Lock()

    def run(lang: str):
        text = translate_batch(
            lang,
            [{"slug": "__welcome__", **source}],
            model=model,
            force=force,
            max_tokens=4000,
        )[0]
        return lang, text

    targets = []
    for lang in languages:
        for name in (f"app_{lang}.arb",):
            path = ARB_DIR / name
            if path.exists():
                targets.append((lang, path))
    log(f"ARB: {len(targets)} welcome target(s)")

    with concurrent.futures.ThreadPoolExecutor(
        max_workers=int(os.environ.get("KB_I18N_WORKERS", "6"))
    ) as pool:
        futures = [pool.submit(run, lang) for lang, _ in targets]
        for fut in concurrent.futures.as_completed(futures):
            lang, text = fut.result()
            for _, path in targets:
                if path.name == f"app_{lang}.arb":
                    with write_lock:
                        add_welcome_keys(path, text)
                    log(f"ARB welcome: {path.name}")


def add_welcome_keys(path: Path, translated: dict[str, Any]) -> None:
    text = path.read_text()
    try:
        current = json.loads(text)
    except Exception:
        current = {}
    missing = [k for k in WELCOME_KEYS if k not in current]
    if not missing:
        return
    anchor = '"profileWelcomeSubtitle":'
    lines = []
    for key in missing:
        val = translated.get(key, "")
        if not val:
            continue
        lines.append(f'  {json.dumps(key)}: {json.dumps(val, ensure_ascii=False)},')
    if not lines:
        return
    block = "\n".join(lines) + "\n"
    if anchor in text:
        # Insert after the line containing the anchor.
        idx = text.index(anchor)
        end = text.index("\n", idx)
        text = text[: end + 1] + block + text[end + 1 :]
    else:
        idx = text.rfind("}")
        text = text[:idx] + block + text[idx:]
    json.loads(text)
    path.write_text(text)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--languages",
        default="",
        help="Comma-separated target codes (default: every kb_*.json except English).",
    )
    parser.add_argument("--only-kb", action="store_true")
    parser.add_argument("--only-welcome", action="store_true")
    parser.add_argument("--force", action="store_true", help="Ignore the response cache.")
    parser.add_argument("--batch-size", type=int, default=3)
    parser.add_argument("--changed-since", default="", help="Only KB articles whose English differs from this git ref.")
    parser.add_argument("--model", default="deepseek-v4-flash")
    args = parser.parse_args()

    if args.only_kb and args.only_welcome:
        parser.error("choose one of --only-kb / --only-welcome")

    if args.languages.strip():
        languages = [s.strip() for s in args.languages.split(",") if s.strip()]
    else:
        languages = sorted(
            p.stem.removeprefix("kb_")
            for p in KB_DIR.glob("kb_*.json")
            if p.stem != "kb_en"
        )
    # Always include the ARB-only aliases when translating welcome copy.
    welcome_langs = sorted(set(languages + ["pt", "zh"]))

    if not args.only_welcome:
        translate_kb(
            languages,
            model=args.model,
            batch_size=args.batch_size,
            force=args.force,
            changed_since=args.changed_since,
        )
    if not args.only_kb:
        translate_welcome(welcome_langs, model=args.model, force=args.force)


if __name__ == "__main__":
    main()
