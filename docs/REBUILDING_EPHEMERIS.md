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

## Known gap: the 300-asteroid table

`ast300_cheb.bin`, the 300-asteroid Chebyshev table, is derived from
`codes_300ast_20100725.bsp`, but **its converter is not in this repository**.
`pack_cleanroom_ephe.py` reads an existing `ast300_cheb.bin` and does not make
one. Until a converter is added, a rebuild from scratch must take
`ast300_cheb.bin` from a release. Everything else rebuilds from the sources above.

## If you can't download 4 GB

`scripts/fetch_ephemeris_blob.sh` fetches the already-packed mobile blob
named in `ephe/EPHE_SOURCE` (as verified shards, or as one file if the pin names
`url=`) and checks its SHA-256.

## Hosting the packed blob as GitHub shards

`ephe_blob.bin` is larger than GitHub's 100 MB repository-file limit in some
profiles, and Git LFS is not used for ephemeris data. The release path therefore
stores it as verified parts:

```sh
scripts/shard_ephemeris_blob.py --input core/LaminarOne/ephe/ephe_blob.bin
```

The script emits the smallest number of parts that is both at least **10** and
keeps each part under **20 MiB**. For the current mobile blob (123.6 MiB) that is
10 parts of about 12.4 MiB. Every part and the reassembled blob are checked by
SHA-256. The output lives in `core/LaminarOne/ephe/shards/` (git-ignored) and
contains `ephe_blob.parts.json`.

The current mobile blob is published as the `ephemeris-mobile-2` release
(whole-blob SHA `fe19e4e1…aedc0`), and `EPHE_SOURCE` pins its manifest. A
download of that release through `fetch_ephemeris_blob.sh` was verified
end-to-end: ten part checks, one concatenation, one final SHA.

`scripts/publish_ephemeris_release.sh TAG` packs, shards, uploads every part
plus the manifest as GitHub release assets, and pins the manifest in
`EPHE_SOURCE`. `scripts/fetch_ephemeris_blob.sh` downloads the parts, verifies
the manifest, each shard, and the final concatenation before installing one
contiguous `ephe_blob.bin`. Build scripts never need to know about sharding:
they consume the same single file as before.

Use `--parts N` to force an exact count, or `--max-part-size BYTES` to change
the ceiling. The default is deliberately conservative: a 10-part floor keeps
each asset comfortably inside GitHub's per-file guidance, and a flaky download
only has to retry a ~12 MB part instead of the whole 124 MB blob.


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
