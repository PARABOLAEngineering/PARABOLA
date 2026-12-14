# Rebuilding PARABOLA's ephemeris from NASA/JPL sources

Everything PARABOLA computes positions from is public-domain data from NASA/JPL
and the U.S. Naval Observatory. This page lets anyone rebuild
`core/LaminarOne/ephe/ephe_blob.bin` from those sources.

## 1. Download the sources (about 4 GB)

```sh
scripts/fetch_ephemeris_sources.sh
```

Each file comes from its publisher over HTTPS and is checked against the SHA-256
pinned in `core/LaminarOne/ephe/EPHE_SOURCES.sha256`. A file that differs is
refused.

| File | Size | From | What it is |
|---|---:|---|---|
| `de441_part-1.bsp` | 1.65 GB | NAIF | JPL DE441, planets, Sun and Moon, −13200 to 1969 |
| `de441_part-2.bsp` | 1.66 GB | NAIF | JPL DE441, 1969 to 17191 |
| `sb441-n16.bsp` | 646 MB | JPL SSD | 16 large asteroids (Ceres, Pallas, Juno, Vesta, …) integrated with DE441 |
| `codes_300ast_20100725.bsp` | 59 MB | NAIF | 300 asteroids, Jim Baer's CODES fit |
| `codes_300ast_20100725.cmt`, `.tf` | small | NAIF | Its notes and name/ID frame kernel |
| `tai-utc.dat` | 3 KB | USNO | Leap seconds |
| `finals2000A.all` | 3.8 MB | USNO | Earth orientation (UT1−UTC); republished weekly, so not pinned |

Chiron and Pholus come from JPL Horizons; `pack_cleanroom_ephe.py` asks
Horizons for them itself (`ssd.jpl.nasa.gov/api/horizons.api`).

Use `--small` to skip DE441 if you only need the asteroid and time tables.

## 2. Convert and pack

```sh
cd core/LaminarOne
rustc -O -o /tmp/pack_de441 pack_de441.rs && /tmp/pack_de441 ephe   # → de441_cheb.bin, sb441_c4_cheb.bin
python3 pack_cleanroom_ephe.py                                      # → tables, centaurs, container
python3 pack_ephe.py --profile full                                 # → ephe_blob.bin (CZ-01)
```

`pack_ephe.py --profile mobile` builds the smaller 1550–2650 blob that the
mobile apps ship. Compare the result with the SHA-256s in
`ephe/CLEANROOM_PROVENANCE.md`.

## The 300-asteroid converter gap

`ast300_cheb.bin`, the 300-asteroid Chebyshev table, is derived from
`codes_300ast_20100725.bsp`, but **its converter is not in this repository**.
`pack_cleanroom_ephe.py` reads an existing `ast300_cheb.bin` and does not make
one. A rebuild therefore fetches that one table instead of generating it:

```sh
scripts/ensure_ephemeris_blob.sh --rebuild-from-sources
```

The script reads `ephe/EPHE_INPUTS` (pinned by the publisher, see below), downloads
`ast300_cheb.bin` as verified shards, and only then packs. Everything else still
rebuilds from the NASA/JPL/USNO sources above. Adding a real converter for
`codes_300ast_20100725.bsp` would retire this pin.

## One entry point: `ensure_ephemeris_blob.sh`

```sh
scripts/ensure_ephemeris_blob.sh                        # full span, cheapest source
scripts/ensure_ephemeris_blob.sh --profile mobile       # 1550..2650 span
scripts/ensure_ephemeris_blob.sh --profile full --rebuild-from-sources
PARABOLA_EPHE_ALLOW_EXISTING=1 scripts/ensure_ephemeris_blob.sh --profile full
```

It prefers, in order (cheapest first):

1. an existing `ephe_blob.bin` that matches the SHA-256 pinned in `EPHE_SOURCE`,
2. the published blob, downloaded as verified shards by `fetch_ephemeris_blob.sh`,
3. a clean-room rebuild from the NASA/JPL sources.

It reads the coverage span from the blob header (`PARABOLA-EPHE-00`, two `i32`
years at offsets 24/28), not from the `profile=` label in `EPHE_SOURCE`, so a
blob that covers more than the requested span is accepted. In practice the
published ~124 MiB blob downloads in seconds; rebuilding the full blob from
scratch took about 3.5 minutes on an Apple Silicon Mac with the kernels already
cached, and `pack_de441.rs` alone needs the two ~3 GB DE441 halves.

## Hosting every large data file as GitHub shards

Nothing larger than 100 MB is ever committed (Git rejects it, and Git LFS is not
used for ephemeris data); the readiness script fails if a tracked file grows past
that limit. Large files live on GitHub releases as verified shards:

| File | Size | Needed for | Pinned in |
| :--- | ---: | :--- | :--- |
| `ephe_blob.bin` | ~124 MiB | every build and run | `core/LaminarOne/ephe/EPHE_SOURCE` |
| `ast300_cheb.bin` | ~21 MiB | `--rebuild-from-sources` | `core/LaminarOne/ephe/EPHE_INPUTS` |
| `de441_cheb.bin` | ~928 MiB | faster rebuilds (optional) | `EPHE_INPUTS`, `optional=true` |
| `sb441_c4_cheb.bin` | ~62 MiB | faster rebuilds (optional) | `EPHE_INPUTS`, `optional=true` |
| `mpcorb.bin.gz` | ~56 MiB | Every Known Asteroid DLC | `crates/parabola-store/src/asteroid_dlc.rs` |

```sh
# shard, upload, and re-pin the blob (plus the ast300 table)
scripts/publish_ephemeris_release.sh --with-build-inputs ephemeris-full-3
# also ship the ~1 GB DE441/SB441 intermediates so rebuilds skip the SPK download
scripts/publish_ephemeris_release.sh --with-build-inputs --with-derived-kernels ephemeris-full-3
# stage the shards and the pins without touching GitHub
SKIP_UPLOAD=1 scripts/publish_ephemeris_release.sh --with-build-inputs TAG
```

`scripts/shard_ephemeris_blob.py` splits each file into the smallest number of
parts that is both at least **10** and under **20 MiB** (~12.4 MiB each for the
124 MiB blob, ~9.3 MiB for `ast300_cheb.bin`), writes a manifest with per-part and
whole-file SHA-256, and re-verifies the reassembly. Fetching is handled by
`scripts/fetch_shards.sh` for any manifest: it checks the manifest SHA, every
part's SHA and size, and the reassembled file before installing atomically.
`scripts/fetch_ephemeris_blob.sh` and `scripts/fetch_ephemeris_inputs.sh` are
thin wrappers that read the pins.

Uploading needs a GitHub token with `contents: write`: `GITHUB_TOKEN`/`GH_TOKEN`,
`gh` if installed, or the same stored credential `git` already uses for
github.com (macOS Keychain). `scripts/github_release_upload.py` handles the REST
API so re-runs only send missing assets.

`scripts/test_sharded_fetch.sh` proves the whole path offline: it splits a file,
serves the parts on loopback, fetches them back, compares byte for byte, and
checks that a tampered part, a wrong pin, and an already-verified file are
handled correctly. `scripts/verify_release_readiness.sh` runs it.

> **History:** the `ephemeris-mobile-2` release was deleted together with its tag
> during repository cleanup, so the old pin returns 404. `ensure_ephemeris_blob.sh`
> says so explicitly; re-publish with the commands above and commit the refreshed
> `EPHE_SOURCE`/`EPHE_INPUTS`.

## Every known asteroid: the MPCORB catalogue (optional download)

The 300-asteroid table covers the largest bodies with JPL's own fit. Everything
else the Minor Planet Center has catalogued (about 1.6 million objects: numbered,
provisional, TNOs, centaurs, near-Earth objects) comes from MPCORB:

```sh
scripts/publish_mpcorb_release.sh            # download, pack, gzip, shard, upload, re-pin
SKIP_UPLOAD=1 scripts/publish_mpcorb_release.sh   # build and pin locally only
```

`scripts/pack_mpcorb.py` turns `mpcorb_extended.json.gz` (185 MB) into
`core/LaminarOne/ephe/mpcorb.bin` (about 89 MiB): one 48-byte record per object,
sorted by key, memory-mapped at run time. Angles and eccentricity are stored as
scaled integers, which loses nothing at MPCORB's published precision. A numbered
object's body ID is `10000 + number`; an object known only by a provisional
designation ("2024 AB12") gets `10⁹ + a code computed from the designation`, so
its ID survives catalogue updates.

Positions are not a Kepler ellipse from the epoch: `core/LaminarOne/src/mpcorb.rs`
integrates each orbit (Dormand–Prince 5(4), adaptive) under the Sun, the eight
planets and the Moon, taken from the mounted DE441 blob. Against JPL's fits for
the same asteroids the geocentric difference is under 1″ for 1950–2050 and a few
arcseconds by 1900 (Eros, a near-Earth asteroid, reaches 33″ by 2100);
`cargo test -p laminar_one --release mpcorb -- --ignored --nocapture` prints the
comparison. A cold position takes 40–500 ms; nearby times (light-time, speed) reuse
the last integrated state.

Hosting: the gzipped catalogue (59 MB) is split into ten verified shards with
`scripts/shard_ephemeris_blob.py` and published as a GitHub release. The app pins
the manifest URL and SHA-256 in `crates/parabola-store/src/asteroid_dlc.rs`,
downloads the shards (Chart Defaults → Every Known Asteroid), and the core checks
every part and the whole before unpacking into `PARABOLA_DLC_DIR` (Android:
no-backup storage; desktop: the platform data directory under `PARABOLA/dlc`).
Source checkouts and debug builds use `core/LaminarOne/ephe/mpcorb.bin` directly,
and Android debug APKs bundle it as an uncompressed asset.
