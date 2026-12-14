#!/usr/bin/env python3
"""Create or update a GitHub release and upload assets with the REST API.

PARABOLA hosts its large, verified ephemeris data as GitHub release assets
(each file is split into shards under ~20 MiB so no single asset approaches
GitHub's limits). `gh` is convenient but is not installed everywhere, so this
script talks to the REST API directly with only the standard library.

The token is read from GITHUB_TOKEN / GH_TOKEN / PARABOLA_GITHUB_TOKEN, or from
the same credential store `git` already uses for github.com (macOS Keychain,
`credential.helper=osxkeychain`, etc.), so CI needs no extra setup and a
developer machine needs no pasted secret.

    python3 scripts/github_release_upload.py \
      --repo PARABOLAEngineering/PARABOLA --tag ephemeris-full-3 \
      --title "Ephemeris data (ephemeris-full-3)" --notes-file RELEASE_NOTES.md \
      parts/*.part-* parts/*.parts.json

Uploading is resumable: an asset whose name exists with the expected size is
skipped, so re-running after a network failure only sends what is missing.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://api.github.com"
UPLOADS = "https://uploads.github.com"
TOKEN_ENV = ("GITHUB_TOKEN", "GH_TOKEN", "PARABOLA_GITHUB_TOKEN")
RETRIES = 4


def resolve_token() -> tuple[str | None, str]:
    for name in TOKEN_ENV:
        value = os.environ.get(name)
        if value:
            return value.strip(), name
    try:
        proc = subprocess.run(
            ["git", "credential", "fill"],
            input="protocol=https\nhost=github.com\n\n",
            capture_output=True,
            text=True,
            timeout=30,
        )
    except (OSError, subprocess.SubprocessError):
        return None, "none"
    for line in proc.stdout.splitlines():
        if line.startswith("password="):
            return line.split("=", 1)[1].strip(), "git credential store"
    return None, "none"


def mask(token: str) -> str:
    return f"{token[:4]}…{token[-4:]}" if len(token) > 12 else "…"


def call(
    method: str,
    url: str,
    token: str,
    payload: dict | None = None,
    *,
    body: bytes | None = None,
    content_type: str = "application/json",
    ok: tuple[int, ...] = (200, 201),
):
    """Issue one request, retrying transient failures and rate limits."""
    data = body
    headers = {
        "Authorization": f"token {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "parabola-release-uploader",
    }
    if payload is not None:
        data = json.dumps(payload).encode()
    if data is not None:
        headers["Content-Type"] = content_type
    last = None
    for attempt in range(RETRIES):
        request = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(request, timeout=600) as response:
                status = response.status
                text = response.read()
                if status in ok:
                    return json.loads(text) if text else {}
                last = f"HTTP {status}: {text[:300]!r}"
        except urllib.error.HTTPError as exc:
            text = exc.read().decode("utf-8", "replace")
            if exc.code in (401, 403, 404, 422):
                raise
            last = f"HTTP {exc.code}: {text[:300]}"
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            last = str(exc)
        if attempt + 1 < RETRIES:
            delay = 2 ** attempt
            print(f"    transient failure ({last}); retrying in {delay}s", file=sys.stderr)
            time.sleep(delay)
    raise SystemExit(f"ERROR: {method} {url} failed after {RETRIES} attempts: {last}")


def find_release(repo: str, tag: str, token: str) -> dict | None:
    url = f"{API}/repos/{repo}/releases/tags/{urllib.parse.quote(tag, safe='')}"
    try:
        return call("GET", url, token, ok=(200,))
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return None
        raise


def existing_assets(repo: str, release_id: int, token: str) -> dict[str, dict]:
    assets: dict[str, dict] = {}
    page = 1
    while True:
        url = f"{API}/repos/{repo}/releases/{release_id}/assets?per_page=100&page={page}"
        batch = call("GET", url, token, ok=(200,))
        if not batch:
            break
        for asset in batch:
            assets[asset["name"]] = asset
        page += 1
    return assets


def main() -> int:
    parser = argparse.ArgumentParser(description="Upload release assets with the GitHub REST API.")
    parser.add_argument("--repo", required=True, help="OWNER/REPO")
    parser.add_argument("--tag", required=True)
    parser.add_argument("--title", default="")
    parser.add_argument("--notes", default="")
    parser.add_argument("--notes-file", type=Path)
    parser.add_argument("--prerelease", action="store_true")
    parser.add_argument(
        "--replace",
        action="store_true",
        help="Re-upload assets whose size differs (default). Pass --no-replace to fail instead.",
    )
    parser.add_argument("--no-replace", dest="replace", action="store_false")
    parser.add_argument("files", nargs="+", type=Path)
    args = parser.parse_args()

    token, source = resolve_token()
    if not token:
        print(
            "ERROR: no GitHub token. Set GITHUB_TOKEN (or GH_TOKEN), or sign in with `gh auth login`\n"
            "       / a stored git credential for github.com.",
            file=sys.stderr,
        )
        return 1
    print(f"==> Using token from {source} ({mask(token)})")

    missing = [str(path) for path in args.files if not path.is_file()]
    if missing:
        print(f"ERROR: missing files: {', '.join(missing)}", file=sys.stderr)
        return 1

    notes = args.notes
    if args.notes_file:
        notes = args.notes_file.read_text(encoding="utf-8")
    title = args.title or args.tag

    release = find_release(args.repo, args.tag, token)
    if release is None:
        print(f"==> Creating release {args.tag}")
        release = call(
            "POST",
            f"{API}/repos/{args.repo}/releases",
            token,
            payload={
                "tag_name": args.tag,
                "name": title,
                "body": notes,
                "draft": False,
                "prerelease": bool(args.prerelease),
                "make_latest": "false",
            },
        )
    else:
        print(f"==> Release {args.tag} already exists ({release['id']})")
    release_id = release["id"]

    assets = existing_assets(args.repo, release_id, token)
    uploaded = skipped = 0
    failures: list[str] = []
    for path in args.files:
        name = path.name
        size = path.stat().st_size
        current = assets.get(name)
        if current and current.get("size") == size:
            print(f"==> {name} already uploaded ({size} bytes)")
            skipped += 1
            continue
        if current:
            if not args.replace:
                print(f"ERROR: asset {name} exists with a different size", file=sys.stderr)
                failures.append(name)
                continue
            print(f"==> Replacing {name} ({current.get('size')} -> {size} bytes)")
            call("DELETE", f"{API}/repos/{args.repo}/releases/assets/{current['id']}", token, ok=(204,))
        print(f"==> Uploading {name} ({size} bytes)")
        query = urllib.parse.urlencode({"name": name})
        asset = call(
            "POST",
            f"{UPLOADS}/repos/{args.repo}/releases/{release_id}/assets?{query}",
            token,
            body=path.read_bytes(),
            content_type="application/octet-stream",
            ok=(200, 201),
        )
        uploaded += 1
        # Newer API responses include a `digest`; older ones do not, so the
        # name/size checks above remain the guard in either case.
        assets[name] = {"id": asset["id"], "name": name, "size": size}

    print(f"==> {uploaded} uploaded, {skipped} already present, {len(failures)} failed")
    if failures:
        print(f"ERROR: failed assets: {', '.join(failures)}", file=sys.stderr)
        return 1
    print(f"==> https://github.com/{args.repo}/releases/tag/{urllib.parse.quote(args.tag)}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")[:300]
        print(f"ERROR: GitHub API returned HTTP {exc.code}: {detail}", file=sys.stderr)
        sys.exit(1)
