#!/usr/bin/env python3
"""Static verification for PARABOLA's Linux packages (tarball, Flatpak, Snap).

The Flatpak and Snap artifacts can only be *built* on Linux (snapd/flatpak and
the Flutter Linux toolchain do not exist on macOS or Windows), so this script
validates everything that can be checked without booting a Linux host:

  * the two manifests parse and declare the same identity,
  * every local source/icon/desktop/metainfo file a manifest references exists,
  * .desktop and AppStream metadata are consistent with the app id,
  * the Flatpak manifest and scripts/build_flatpak.sh agree on sandbox flags,
  * the generated Snap metadata agrees with snap/snapcraft.yaml,
  * the launcher can find the bundle from both /app and $SNAP layouts,
  * the ephemeris blob path baked into the launcher is the one the bundles ship.

Run it on any OS:  python3 scripts/verify_linux_packaging.py
"""

from __future__ import annotations

import json
import os
import re
import struct
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_ID = "science.deptoftheunseen.parabola"
FLATPAK_MANIFEST = ROOT / "packaging/flatpak" / f"{APP_ID}.yml"
SNAP_MANIFEST = ROOT / "snap/snapcraft.yaml"
DESKTOP = ROOT / "packaging/linux" / f"{APP_ID}.desktop"
METAINFO = ROOT / "packaging/linux" / f"{APP_ID}.metainfo.xml"
ICON = ROOT / "packaging/linux" / f"{APP_ID}.png"
LAUNCHER = ROOT / "packaging/linux/parabola-launcher.sh"
BUILD_FLATPAK = ROOT / "scripts/build_flatpak.sh"
BUILD_SNAP = ROOT / "scripts/build_snap.sh"

FAILS: list[str] = []
NOTES: list[str] = []


def ok(msg: str) -> None:
    print(f"  [PASS] {msg}")


def fail(msg: str) -> None:
    FAILS.append(msg)
    print(f"  [FAIL] {msg}", file=sys.stderr)


def note(msg: str) -> None:
    NOTES.append(msg)
    print(f"  [NOTE] {msg}")


def check(condition: bool, msg: str, detail: str = "") -> bool:
    if condition:
        ok(msg)
    else:
        fail(f"{msg}{(' — ' + detail) if detail else ''}")
    return condition


def load_yaml(path: Path):
    """Parse YAML with PyYAML when present, else with Ruby's Psych.

    Both exist on GitHub's ubuntu runners (python3-yaml / ruby), and macOS ships
    Ruby, so this never silently degrades to "no checks" by accident.
    """
    try:
        import yaml  # type: ignore

        with path.open("r", encoding="utf-8") as handle:
            return yaml.safe_load(handle)
    except ImportError:
        pass
    try:
        out = subprocess.run(
            ["ruby", "-ryaml", "-rjson", "-e", "puts YAML.load_file(ARGV[0]).to_json", str(path)],
            capture_output=True,
            text=True,
            check=True,
        )
        return json.loads(out.stdout)
    except (OSError, subprocess.CalledProcessError, json.JSONDecodeError) as exc:
        fail(f"cannot parse {path.relative_to(ROOT)} ({exc})")
        return None


def png_size(path: Path) -> tuple[int, int] | None:
    with path.open("rb") as handle:
        head = handle.read(24)
    if head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", head[16:24])


def flatpak_sandbox_flags(manifest: dict) -> set[str]:
    """Normalise finish-args to (kind, value) pairs so they compare with build-finish."""
    pairs = set()
    for arg in manifest.get("finish-args", []) or []:
        kind, _, value = str(arg).lstrip("-").partition("=")
        pairs.add((kind, value))
    return pairs


def build_flatpak_flags(script: str) -> set[str]:
    """Collect the flags the manual (non flatpak-builder) path passes to build-finish."""
    pairs = set()
    for match in re.finditer(r"^\s*(--(?:share|socket|device|talk-name|filesystem|allow|env))(=([^\s\\]+))?", script, re.M):
        kind = match.group(1).lstrip("-")
        value = match.group(3) or ""
        # build_flatpak.sh picks input, or all on Flatpak older than 1.15.6; the manifest asks for input.
        pairs.add((kind, "input" if value == '"$INPUT_DEVICE"' else value))
    return pairs


def main() -> int:
    print("==> 1. Manifest identity, structure & local sources")
    flatpak = load_yaml(FLATPAK_MANIFEST)
    snap = load_yaml(SNAP_MANIFEST)

    if isinstance(flatpak, dict):
        check(flatpak.get("app-id") == APP_ID, f"Flatpak app-id is {APP_ID}", str(flatpak.get("app-id")))
        for key in ("runtime", "runtime-version", "sdk", "command"):
            check(bool(flatpak.get(key)), f"Flatpak manifest declares '{key}'", "missing")
        check(
            flatpak.get("runtime-version", "").split(".")[0] == "51",
            "Flatpak targets the org.gnome.Platform 51 runtime",
            str(flatpak.get("runtime-version")),
        )
        check(
            flatpak.get("command") == "parabola",
            "Flatpak command matches the installed launcher name",
            str(flatpak.get("command")),
        )
        check(
            "rust-stable" not in json.dumps(flatpak),
            "Flatpak manifest needs no Rust SDK extension (it packages a prebuilt bundle)",
        )
        modules = flatpak.get("modules") or []
        check(len(modules) == 1, "Flatpak manifest declares exactly one module", f"{len(modules)} modules")
        if modules:
            module = modules[0]
            commands = "\n".join(module.get("build-commands") or [])
            for needle in (
                "/app/lib/parabola",
                "/app/bin/parabola",
                "/app/share/applications",
                "/app/share/metainfo",
                "/app/share/icons/hicolor/512x512/apps",
            ):
                check(needle in commands, f"Flatpak installs {needle}")
            sources = module.get("sources") or []
            check(bool(sources), "Flatpak module declares sources", "none")
            missing = []
            unchecked = []
            for source in sources:
                rel = source.get("path")
                if not rel:
                    continue
                target = (FLATPAK_MANIFEST.parent / rel).resolve()
                if target.exists():
                    continue
                # The Linux bundle is produced by scripts/build_linux_bundle.sh on
                # a Linux host; on macOS (or before the bundle exists) its absence
                # is expected rather than a manifest defect.
                if source.get("type") == "dir":
                    unchecked.append(rel)
                    continue
                missing.append(f"{rel} -> {target}")
            check(not missing, "Every Flatpak source path resolves from the manifest", "; ".join(missing))
            if unchecked:
                note(
                    "dist/linux-bundle is not present on this host, so "
                    + ", ".join(unchecked)
                    + " could not be resolved here; Linux CI re-runs this check after build_linux_bundle.sh."
                )
            dir_sources = [s for s in sources if s.get("type") == "dir"]
            if dir_sources:
                note(
                    "The local manifest uses type: dir sources for the prebuilt bundle (offline, "
                    "deterministic); Flathub builds the generated archive-source manifest from "
                    "scripts/gen_flathub_manifest.py."
                )

    if isinstance(snap, dict):
        check(snap.get("name") == "parabola", "snapcraft.yaml snap name is parabola", str(snap.get("name")))
        check(snap.get("base") == "core24", "snapcraft.yaml targets core24", str(snap.get("base")))
        for key in ("version", "summary", "description", "license", "confinement", "grade", "icon"):
            check(bool(snap.get(key)), f"snapcraft.yaml declares '{key}'", "missing")
        apps = snap.get("apps") or {}
        for app in ("parabola", "cli", "apheliond"):
            check(app in apps, f"snapcraft.yaml declares the '{app}' app")
            if app in apps:
                command = apps[app].get("command", "")
                check(bool(command) and command.startswith("bin/"), f"snap '{app}' runs a bin/ command", command)
        check(
            "gnome" in (apps.get("parabola", {}).get("extensions") or []),
            "snap parabola app uses the gnome extension",
            str(apps.get("parabola", {}).get("extensions")),
        )
        parts = snap.get("parts") or {}
        check("parabola-bundle" in parts, "snapcraft.yaml declares the parabola-bundle part")
        part = parts.get("parabola-bundle", {})
        check(part.get("plugin") == "dump", "parabola-bundle uses the dump plugin", str(part.get("plugin")))
        organize = part.get("organize") or {}
        check(
            organize.get("dist/linux-bundle") == "lib/parabola",
            "snap organize maps dist/linux-bundle to lib/parabola",
            str(organize),
        )
        check("override-prime" in part, "snapcraft.yaml installs the CLI/daemon/desktop in override-prime")
        prime = str(part.get("override-prime") or "")
        for needle in ("parabola-cli", "apheliond", "meta/gui/parabola.desktop", "Icon=${SNAP}/meta/gui/parabola.png"):
            check(needle in prime, f"override-prime handles {needle}")

    print("==> 2. Desktop entry, AppStream metadata, icon")
    desktop = DESKTOP.read_text(encoding="utf-8")
    desktop_keys = dict(
        line.split("=", 1) for line in desktop.splitlines() if "=" in line and not line.startswith("[")
    )
    for key in ("Type", "Name", "Exec", "Icon", "Categories", "StartupWMClass"):
        check(key in desktop_keys, f"desktop entry declares {key}")
    check(desktop_keys.get("Type") == "Application", "desktop entry is an Application")
    check(desktop_keys.get("Icon") == APP_ID, "desktop entry icon name equals the app id", desktop_keys.get("Icon", ""))
    check(
        desktop_keys.get("StartupWMClass") == APP_ID,
        "desktop entry StartupWMClass equals the app id",
        desktop_keys.get("StartupWMClass", ""),
    )
    check(
        desktop_keys.get("Exec", "").split()[0] == "parabola",
        "desktop entry Exec matches the packaged binary name",
        desktop_keys.get("Exec", ""),
    )

    try:
        metainfo = ET.parse(METAINFO).getroot()
    except ET.ParseError as exc:
        metainfo = None
        fail(f"metainfo.xml is not well-formed XML ({exc})")
    if metainfo is not None:
        ok("metainfo.xml is well-formed XML")
        check(metainfo.findtext("id") == APP_ID, "metainfo id equals the app id", metainfo.findtext("id") or "")
        check(
            metainfo.get("type") == "desktop-application",
            "metainfo component type is desktop-application",
            metainfo.get("type") or "",
        )
        check(
            metainfo.findtext("launchable") == f"{APP_ID}.desktop",
            "metainfo launchable targets the packaged desktop file",
            metainfo.findtext("launchable") or "",
        )
        for tag in ("metadata_license", "project_license", "summary", "developer", "content_rating"):
            check(metainfo.find(tag) is not None, f"metainfo declares {tag}")
        binaries = {element.text for element in metainfo.findall("provides/binary")}
        for binary in ("parabola", "parabola-cli", "apheliond"):
            check(binary in binaries, f"metainfo provides the {binary} binary", str(sorted(binaries)))
        homepage = metainfo.find("url")
        check(
            homepage is not None and "PARABOLAEngineering" in (homepage.text or ""),
            "metainfo homepage points at the current repository",
            (homepage.text if homepage is not None else "missing"),
        )

    size = png_size(ICON)
    check(size == (512, 512), "packaging icon is a 512x512 PNG", str(size))

    print("==> 3. Launcher bundle discovery (tarball, Flatpak and Snap layouts)")
    launcher = LAUNCHER.read_text(encoding="utf-8")
    for needle in ("$SELF_DIR/../lib/parabola/flutter_ui", "$SNAP/lib/parabola/flutter_ui", "/app/lib/parabola/flutter_ui"):
        check(needle in launcher, f"launcher can resolve the bundle at {needle}")
    check('LD_LIBRARY_PATH="$APP_DIR/lib' in launcher, "launcher puts the bundle lib/ on LD_LIBRARY_PATH")
    check(
        "PARABOLA_EPHE_BLOB:=$APP_DIR/data/ephe_blob.bin" in launcher,
        "launcher points PARABOLA_EPHE_BLOB at data/ephe_blob.bin",
    )
    check(
        'exec "$APP_DIR/flutter_ui"' in launcher,
        "launcher execs the Flutter bundle binary",
    )

    print("==> 4. Sandbox flags: manifest vs the manual build-finish path")
    script = BUILD_FLATPAK.read_text(encoding="utf-8")
    if isinstance(flatpak, dict):
        manifest_flags = flatpak_sandbox_flags(flatpak)
        script_flags = build_flatpak_flags(script)
        only_manifest = sorted(manifest_flags - script_flags)
        only_script = sorted(script_flags - manifest_flags)
        check(
            not only_manifest and not only_script,
            "Flatpak manifest and build_flatpak.sh agree on sandbox flags",
            f"manifest-only={only_manifest} script-only={only_script}",
        )
        for required in ("socket=wayland", "socket=fallback-x11", "device=dri", "share=network"):
            check(required in {f"{k}={v}" for k, v in manifest_flags}, f"Flatpak grants {required}")
        check(
            "socket=pulseaudio" in {f"{k}={v}" for k, v in manifest_flags},
            "Flatpak grants audio playback (socket=pulseaudio)",
        )

    print("==> 4b. Generated Flathub manifest (release tarball sources only)")
    generator = ROOT / "scripts/gen_flathub_manifest.py"
    if not generator.is_file():
        fail("scripts/gen_flathub_manifest.py is missing (Flathub submissions need it)")
    elif isinstance(flatpak, dict):
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "flathub.yml"
            thumb = "0" * 64
            proc = subprocess.run(
                [
                    sys.executable,
                    str(generator),
                    "--bundle-url",
                    f"https://github.com/PARABOLAEngineering/PARABOLA/releases/download/v1.0.0/{APP_ID}-linux-x64.tar.xz",
                    "--bundle-sha256",
                    thumb,
                    "--output",
                    str(out),
                ],
                capture_output=True,
                text=True,
            )
            check(proc.returncode == 0, "scripts/gen_flathub_manifest.py runs", proc.stderr.strip()[:200])
            generated = load_yaml(out) if out.is_file() else None
            if isinstance(generated, dict):
                check(generated.get("app-id") == APP_ID, "Flathub manifest keeps the app id")
                check(
                    generated.get("command") == flatpak.get("command"),
                    "Flathub manifest keeps the command",
                )
                check(
                    generated.get("finish-args") == flatpak.get("finish-args"),
                    "Flathub manifest keeps the sandbox flags",
                )
                gen_modules = generated.get("modules") or []
                check(bool(gen_modules), "Flathub manifest declares the module")
                if gen_modules:
                    src = gen_modules[0].get("sources") or []
                    kinds = [entry.get("type") for entry in src]
                    check("dir" not in kinds, "Flathub manifest has no type: dir sources", str(kinds))
                    archives = [entry for entry in src if entry.get("type") == "archive"]
                    check(len(archives) == 1, "Flathub manifest fetches exactly one archive", str(kinds))
                    if archives:
                        url = str(archives[0].get("url", ""))
                        check(
                            url.startswith("https://github.com/") and url.endswith(".tar.xz"),
                            "Flathub archive URL is the published Linux tarball",
                            url,
                        )
                        check(
                            len(str(archives[0].get("sha256", ""))) == 64,
                            "Flathub archive source is SHA-256 pinned",
                        )
                    files = [entry for entry in src if entry.get("type") == "file"]
                    check(
                        len(files) == 4,
                        "Flathub manifest ships launcher, desktop entry, AppStream metadata and icon",
                        str(len(files)),
                    )
                    check(
                        gen_modules[0].get("build-commands") == flatpak["modules"][0].get("build-commands"),
                        "Flathub manifest installs the same payload as the local manifest",
                    )

    print("==> 5. Generated Snap metadata vs snapcraft.yaml")
    snap_build = BUILD_SNAP.read_text(encoding="utf-8")
    for needle in (
        "name: parabola",
        "base: core24",
        "icon: meta/gui/icon.png",
        "PARABOLA_EPHE_BLOB: \\$SNAP/lib/parabola/data/ephe_blob.bin",
        "LD_LIBRARY_PATH: \\$SNAP/lib/parabola/lib",
        "default-provider: gnome-46-2404",
        "default-provider: mesa-2404",
        "bin/parabola-snap-launch",
        "snap pack --check-skeleton",
        "unsquashfs -l",
    ):
        check(needle in snap_build, f"build_snap.sh emits/validates {needle.replace(chr(92), '')}")
    for plug in ("desktop", "desktop-legacy", "wayland", "x11", "opengl", "gsettings", "home", "network", "audio-playback"):
        check(
            re.search(rf"^\s*-\s*{re.escape(plug)}$", snap_build, re.M) is not None,
            f"generated snap metadata grants the '{plug}' plug/socket",
        )

    print()
    if NOTES:
        for message in NOTES:
            print(f"  [NOTE] {message}")
    if FAILS:
        print(f"LINUX PACKAGING VERIFICATION FAILED ({len(FAILS)} check(s)).", file=sys.stderr)
        return 1
    print("LINUX PACKAGING VERIFICATION PASSED.")
    print("  Build the real artifacts on Linux: scripts/build_flatpak.sh && scripts/build_snap.sh")
    return 0


if __name__ == "__main__":
    sys.exit(main())
