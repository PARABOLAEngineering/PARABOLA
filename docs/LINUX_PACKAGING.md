# Building PARABOLA's Linux packages (tarball, Flatpak, Snap)

PARABOLA ships three Linux artifacts from one release bundle:

| Artifact | Produced by | Manifest | Install |
| :--- | :--- | :--- | :--- |
| `PARABOLA-linux-<arch>.tar.xz` | `scripts/build_linux_bundle.sh` | — | unpack and run `./flutter_ui` |
| `science.deptoftheunseen.parabola.flatpak` | `scripts/build_flatpak.sh` | `packaging/flatpak/science.deptoftheunseen.parabola.yml` | `flatpak install --user <file>` |
| `parabola_<version>_<arch>.snap` | `scripts/build_snap.sh` | `snap/snapcraft.yaml` (project) / generated `meta/snap.yaml` (direct pack) | `sudo snap install --dangerous <file>` |

All three embed the same payload: the Flutter Linux bundle, `lib/libparabola.so`,
`parabola-cli`, `apheliond`, and `data/ephe_blob.bin`.

The bundle is built without gtk-layer-shell, because the Snap, Flatpak and Steam
runtimes do not carry that library and the app would not start.

**Steam:** `PARABOLA_EDITION=steam scripts/build_linux_bundle.sh` writes the depot
folder `dist/steam/linux-<arch>`; the launch command is `parabola`. In
Steamworks, set the depot to Steam Linux Runtime 3.0 (sniper): runtime 4 has no
GTK 3. The app was started in sniper on 2026-12-16. This edition has
no ads, no donation links and no `parabola-cli`. On Windows, set
`$env:PARABOLA_EDITION = "steam"` before `scripts\build_windows_release.ps1`; the
folder is `dist\steam\windows-<arch>` and the launch command is `flutter_ui.exe`.

## 1. The build host must be Linux

`scripts/build_linux_bundle.sh` compiles the Rust core and runs
`flutter build linux`. Neither Flutter's Linux desktop toolchain nor the
Flatpak/Snap tooling (`flatpak`, `ostree`, `snapd`, `snapcraft`, `unsquashfs`)
can run on macOS or Windows. On a Mac, use one of:

* GitHub Actions — `release.yml` → `build-linux-x64` (x64 on `ubuntu-22.04`,
  arm64 on `ubuntu-22.04-arm`) does the whole flow, Flatpak and Snap included.
* A Linux container/host with Docker or Podman:
  `docker run --rm -it -v "$PWD:/work" -w /work ubuntu:22.04 bash`, then install
  the dependencies listed in `.github/workflows/release.yml` and run
  `scripts/build_flatpak.sh && scripts/build_snap.sh --pack-direct`.
* `scripts/build_linux_bundle.sh` already falls back to compiling the Rust
  workspace inside `rust:1-bullseye` when the host glibc is too new, but that
  container needs Docker/Podman, and Flutter still has to run on the Linux host.

What you *can* do on macOS (and what CI does before the Linux jobs) is validate
the packaging metadata without building anything — see section 5.

## 2. The ephemeris blob comes first

Every Linux artifact embeds `core/LaminarOne/ephe/ephe_blob.bin` (~124 MiB,
`PARABOLA-EPHE-00` container, full `-13000..+17000` coverage). It is not tracked
in Git. Use:

```sh
scripts/ensure_ephemeris_blob.sh --profile full
```

The script prefers the cheapest source that actually covers the requested span:

1. an existing blob whose SHA-256 matches the pin in `core/LaminarOne/ephe/EPHE_SOURCE`,
2. the published blob, downloaded as verified shards by `scripts/fetch_ephemeris_blob.sh`,
3. a clean-room rebuild from NASA/JPL data (`--rebuild-from-sources`), fetching the
   rebuild inputs pinned in `core/LaminarOne/ephe/EPHE_INPUTS`.

It reads the coverage span from the blob header, not from the `profile=` label
in `EPHE_SOURCE`, so a blob that covers more than requested is accepted.
`PARABOLA_EPHE_ALLOW_EXISTING=1` packages a narrower blob on purpose.

> **Note:** the old pin (`ephemeris-mobile-2`) was deleted together with its tag
> during repository cleanup, so its download returns 404 until it is re-published
> with `scripts/publish_ephemeris_release.sh --with-build-inputs <tag>`, which also
> re-pins `EPHE_SOURCE`/`EPHE_INPUTS`. Publishing and verification of every large
> data file (blob, asteroid table, optional DE441 intermediates) is described in
> `docs/REBUILDING_EPHEMERIS.md`; `scripts/test_sharded_fetch.sh` exercises the
> fetch path offline.

## 3. Flatpak

`scripts/build_flatpak.sh` has two modes:

* default (no Flatpak SDK installed): stages the bundle by hand, calls
  `flatpak build-finish`, `flatpak build-export`, `flatpak build-bundle`. Needs
  `flatpak` and `ostree` only. This is what CI uses.
* `--use-flatpak-builder`: runs `flatpak-builder` against the manifest, which
  needs `org.gnome.Platform`/`org.gnome.Sdk` 51 installed (or
  `--install-deps-from=flathub`).

```sh
scripts/ensure_ephemeris_blob.sh --profile full
scripts/build_linux_bundle.sh
scripts/build_flatpak.sh                    # → dist/flatpak/*.flatpak
scripts/build_flatpak.sh --use-flatpak-builder
flatpak install --user dist/flatpak/PARABOLA-*-x86_64.flatpak
flatpak run science.deptoftheunseen.parabola
```

Notes:

* The launcher resolves `/app/lib/parabola` from `/app/bin`, so the sandbox needs
  no extra environment. `PARABOLA_EPHE_BLOB` defaults to
  `/app/lib/parabola/data/ephe_blob.bin`, and the vault defaults to
  `$XDG_DATA_HOME/PARABOLA_VAULT`, which inside the sandbox is
  `~/.var/app/science.deptoftheunseen.parabola/data/PARABOLA_VAULT`.
* Sandbox flags live in two places (`finish-args` in the manifest and the
  `flatpak build-finish` call in the script); `scripts/verify_linux_packaging.py`
  fails if they diverge.
* The manifest uses `type: dir` sources for the prebuilt bundle, which is
  deliberate: it builds offline from a checkout. Flathub's builders cannot read
  `type: dir` sources, so a submission uses the generated manifest instead:

  ```sh
  python3 scripts/gen_flathub_manifest.py \
    --bundle-url https://github.com/PARABOLAEngineering/PARABOLA/releases/download/v1.0.0/PARABOLA-linux-x64.tar.xz \
    --bundle-sha256 <sha256 of that tarball> \
    --output build/flathub/science.deptoftheunseen.parabola.yml
  ```

  It keeps the app id, runtime, sandbox flags and install commands identical and
  swaps the sources for one SHA-256-pinned `type: archive` (the published Linux
  tarball) plus the four `type: file` identity files, which the workflow stages
  next to the manifest in the Flathub repository. `scripts/verify_linux_packaging.py`
  checks exactly that, and the `publish-flathub` job builds it with
  `flatpak-builder --install-deps-from=flathub`, so a Flathub CI run compiles the
  same recipe locally before a PR is opened.

## 4. Snap

Two paths, same payload:

* `scripts/build_snap.sh` → `snapcraft pack` when `snapcraft` exists. Uses
  `snap/snapcraft.yaml` (core24, `gnome` extension, `dump` plugin, `organize`
  maps `dist/linux-bundle` → `lib/parabola`, `override-prime` installs the CLI,
  daemon and desktop file).
* `scripts/build_snap.sh --pack-direct` → writes `meta/snap.yaml` by hand and
  calls `snap pack`. This is what CI uses because `snapcraft` needs LXD or
  `--destructive-mode`, which GitHub runners do not offer.

```sh
scripts/ensure_ephemeris_blob.sh --profile full
scripts/build_linux_bundle.sh
scripts/build_snap.sh                  # → dist/snap/parabola_<ver>_<arch>.snap
scripts/build_snap.sh --pack-direct
sudo snap install --dangerous dist/snap/parabola_*.snap
unsquashfs -l dist/snap/parabola_*.snap | head   # inspect the payload
```

The direct path already:

* runs `snap pack --check-skeleton` before packing (validates `meta/snap.yaml`),
* declares `icon: meta/gui/icon.png`, `title`, `contact` (the Snap Store rejects
  GUI snaps without an icon),
* wires `gnome-46-2404`, `mesa-2404` (`gpu-2404`) and `gtk-common-themes`
  content snaps, the `/usr/share/libdrm` layout and the `desktop-launch` /
  `gpu-2404-provider-wrapper` command chain,
* embeds `PARABOLA_EPHE_BLOB=$SNAP/lib/parabola/data/ephe_blob.bin` and
  `LD_LIBRARY_PATH=$SNAP/lib/parabola/lib`,
* refuses to pack if the bundle is missing `flutter_ui`, `lib/libparabola.so`,
  `data/ephe_blob.bin`, `parabola-cli` or `apheliond`,
* after packing, lists the squashfs and fails if any `PARABOLA_VAULT` path or a
  required payload file is missing.

## 5. Validating the packaging on any OS

```sh
python3 scripts/verify_linux_packaging.py
```

It parses both manifests (PyYAML, or Ruby's Psych when PyYAML is absent), and
checks:

* Flatpak app id, runtime, command, module, install paths, and that every local
  source path resolves;
* snap name, base, apps, plugin/organize/override-prime wiring, `bin/` commands
  and the `gnome` extension;
* `.desktop` (`Type`, `Name`, `Exec`, `Icon`, `StartupWMClass`, `Categories`)
  and AppStream `metainfo.xml` (id, launchable, licenses, `provides`, current
  repository URL);
* the 512×512 icon;
* that the launcher can find the bundle from the tarball, `$SNAP` and `/app`
  layouts, and that it exports the right `LD_LIBRARY_PATH` and `PARABOLA_EPHE_BLOB`;
* that the Flatpak manifest's `finish-args` and `build_flatpak.sh`'s
  `build-finish` flags agree;
* that the generated `meta/snap.yaml` grants the sockets/plugs the GNOME
  extension needs.

When `dist/linux-bundle` exists (i.e. on the Linux build host) it also verifies
the bundle-backed `type: dir` source; on macOS that one is reported as a note.

`scripts/verify_release_readiness.sh` runs this script, and the Linux packaging
CI step runs it again after staging the bundle.

What it cannot check: sandbox permissions at runtime, content-snap versions
(`gnome-46-2404`, `mesa-2404`), Flutter's GTK stack inside the runtime, and the
Snap Store's server-side review. Those need a real Linux run of
`flatpak run` / `snap run`.

## 6. CI wiring

* `.github/workflows/release.yml` → `build-linux-x64` runs
  `ensure_ephemeris_blob.sh`, the parity suite, the bundle build, the packaging
  verifier, then `build_flatpak.sh --reuse-bundle` and
  `build_snap.sh --reuse-bundle --pack-direct`, and uploads the `.tar.xz`,
  `.flatpak` and `.snap`.
* `publish-snap-store` uploads the snaps to the `stable` channel when
  `SNAPCRAFT_STORE_CREDENTIALS` is configured. The credential gate lives on the
  steps, not on the job's `if:` — a job-level `if:` cannot read `env`, and
  breaking that rule invalidates the whole workflow file.
* `publish-flathub` downloads the x64 release artifacts (it has no Flutter or Rust
  toolchain and deliberately does not rebuild anything), extracts the published
  tarball into `dist/linux-bundle`, generates the Flathub manifest from that
  tarball's URL and SHA-256, and builds it with `flatpak-builder --user
  --install-deps-from=flathub` — the same installation the `flatpak remote-add
  --user` configured. With `FLATHUB_PAT` it then stages that validated manifest
  into the Flathub repository and opens an update PR.
