# Third-Party Licenses & Notices

This clean-room experimental build of **PARABOLA** is distributed under the **Apache License, Version 2.0** (`Apache-2.0`; see [LICENSE](LICENSE)) in full compliance with all clean-room engine, ephemeris, dataset, font, Rust crate, and Flutter/Dart dependency licenses listed below.

---

## 1. Clean-Room Ephemeris Core (`core/LaminarOne`)

`LaminarOne` in this branch is an **independent pure-Rust reimplementation** (`Apache-2.0`) built from published astronomical standards and NASA/JPL data. It contains **no third-party ephemeris source code, data files or binaries**; its `swe_*`-compatible C API exists for interoperability only. Some wrapper code is carried over from PARABOLA's earlier AGPL releases and has been relicensed to Apache-2.0 by its sole copyright holder (see `NOTICE`):

- **Reference Frames & Precession-Nutation:** Pure-Rust implementations of IAU 2006 (P03, Fukushima–Williams angles), IAU 2000A_R06 / 2000B nutation, IAU 1980, IAU 1976, Laskar (1986), and Vondrák, Capitaine & Wallace (2011) + 2012 Corrigendum long-span (`±200,000` yr) ecliptic/equatorial precession.
- **Time Scales & ΔT:** TT/TAI/TDB (`Fairhead & Bretagnon 1990`), historical ΔT (`Stephenson, Morrison & Hohenkerk 2016`), and IERS `finals2000A.all` Earth orientation parameters.
- **Analytical Fallback (`MOSEPH`, planets):** Five-zone $C^2$ quintic-Hermite equinoctial + Delaunay/planetary Poisson series (`-3000..+3000`) fitted strictly from NASA/JPL DE441.
- **Analytical Lunar Theory (`SEFLG_MOSEPH` Moon, `SE_INTP_APOG/PERG`, osculating/mean lunar apsides):** S. L. Moshier's truncated ELP2000-85 series (DE404 fit), used under the author's written permission (MIT-style, email of 12 Oct 2026 archived at `github.com/jayeshmepani/jpl-ephemeris/blob/main/docs/permissions/MOSHIER_PERMISSION.md`). The Rust evaluation is original; the periodic coefficient tables are Moshier's (`cmoon.c`), and the 25 secular terms are the published DE404 least-squares fit. See [`docs/PROVENANCE.md`](docs/PROVENANCE.md).
- **Packed Binary Ephemeris (`ephe_blob.bin` / `PARABOLA-CZ-01` & `PARABOLA-DE-01`):** Pure-Rust clean-room patent-free `PARABOLA-CZ-01` ("Laminar-CZ") compressed representation of NASA/JPL DE441, DE440, Chiron, Pholus, SB441 (Ceres, Pallas, Juno, Vesta), and 300-asteroid NAIF CODES archive (`AST300`).

---

## 2. Astronomical & Geospatial Datasets

- **JPL Development Ephemerides DE440, DE441 & Small-Body SPK Ephemerides (AST300 `codes_300ast_20100725.bsp`, Chiron, Pholus, Ceres, Pallas, Juno, Vesta)** — Jet Propulsion Laboratory / California Institute of Technology (Park et al. 2021, *AJ* 161, 105; NAIF SPICE kernels by Boris V. Semenov & CODES/BC405.2 asteroid integration by Jim Baer). U.S. Government Work — Public Domain (17 U.S.C. § 105).
- **MPCORB minor-planet orbit catalogue** (optional download; bundled in debug builds) — the International Astronomical Union's Minor Planet Center, Smithsonian Astrophysical Observatory ([minorplanetcenter.net](https://minorplanetcenter.net/)). This software makes use of data and services provided by the International Astronomical Union's Minor Planet Center. PARABOLA compiles `mpcorb_extended.json.gz` into its own format (`scripts/pack_mpcorb.py`) and integrates the orbits itself.
- **Naked-eye stars (`flutter_ui/assets/planetarium/stars.dat`)**: position, magnitude and colour of 8,404 stars from the Yale Bright Star Catalogue, 5th Revised Ed. (1991), D. Hoffleit and W. H. Warren Jr., Yale University Observatory. Built by `scripts/build_star_field.py`.
- **Bright stars (`core/LaminarOne/src/bright_stars.tsv`)**: positions, motions, parallaxes and magnitudes from the Hipparcos Catalogue (ESA 1997, SP-1200) and its new reduction (van Leeuwen 2007, *A&A* 474, 653); radial velocities from ARIHIP (Astronomisches Rechen-Institut Heidelberg, via GAVO); designations from the Bright Star Catalogue, 5th edition (Hoffleit & Warren 1991, via NASA HEASARC); star names from the **IAU Catalog of Star Names** (IAU Division C Working Group on Star Names), **CC BY 4.0**, joined to the Hipparcos numbers.
- **GeoNames `cities500`** — Geographical gazetteer & IANA timezone lookup data ([geonames.org](https://www.geonames.org/)), licensed under **Creative Commons Attribution 4.0 International (CC BY 4.0)**.
- **Natural Earth Vector Coastlines** — Simplified continent/coastline polygons bundled in Flutter pure-Dart assets, **Public Domain (CC0)**.
- **Icons8 Sunrise & Sunset Glyphs** (`flutter_ui/assets/glyphs/icons8_sunrise.png`, `icons8_sunset.png`) — from [icons8.com](https://icons8.com), used under the **Icons8 Free License** with attribution. Full notice: [flutter_ui/assets/licenses/icons8.txt](flutter_ui/assets/licenses/icons8.txt).

---

## 3. Bundled Typefaces

- **DejaVu Fonts (`DejaVuSans.ttf`, `DejaVuSans-Bold.ttf`)** — Copyright (c) 2003 by Bitstream, Inc.; Copyright (c) 2006 by Tavmjong Bah (see full notice in [flutter_ui/assets/fonts/DEJAVU-LICENSE.txt](flutter_ui/assets/fonts/DEJAVU-LICENSE.txt)). Permissive Bitstream Vera / Arev license.
- **Inter 4.1 (`flutter_ui/assets/fonts/inter/`)**: Copyright (c) 2016 The Inter Project Authors (https://github.com/rsms/inter). Licensed under the **SIL Open Font License 1.1 (OFL-1.1)** (licence text: `flutter_ui/assets/fonts/inter/OFL.txt`). The app's interface typeface. Regular, Medium, SemiBold, Bold and ExtraBold static TTFs, unmodified, from the official v4.1 release.
- **Intel One Mono 1.5.0 (`flutter_ui/assets/fonts/intel_one_mono/`)**: Copyright 2023-2026 The Intel One Mono Project Authors (https://github.com/intel/intel-one-mono), with Reserved Font Name 'Intel'. Licensed under the **SIL Open Font License 1.1 (OFL-1.1)** (licence text: `flutter_ui/assets/fonts/intel_one_mono/OFL.txt`). The optional reading typeface. Regular, Medium and Bold with italics, static TTFs, unmodified, from the official V1.5.0 release.
- **Mononoki Nerd Font (`fonts/MononokiNerdFont-Regular.ttf`)** — Copyright (c) 2015-2023 Matthias Tellen; Nerd Fonts 3.4.0 patch set (Ryan L McIntyre). Licensed under the **SIL Open Font License 1.1 (OFL-1.1)** (see full license text in [MONONOKI-OFL-LICENSE.txt](MONONOKI-OFL-LICENSE.txt)).

---

## 3a. Emoji Artwork & Interface Icons

- **Twemoji graphics v15.1.0 (`flutter_ui/assets/twemoji/`)**: Copyright 2019 Twitter, Inc and other contributors; Copyright 2024 jdecked and contributors. Licensed under **Creative Commons Attribution 4.0 International (CC-BY 4.0)**, https://creativecommons.org/licenses/by/4.0/ (licence text: `flutter_ui/assets/twemoji/LICENSE-GRAPHICS.txt`). Source: https://github.com/jdecked/twemoji, the set listed at allsvgicons.com/pack/twemoji. Used unmodified; `scripts/fetch_twemoji.py` reproduces the download.
- **Framework7 Icons, via the `cupertino_icons` package**: Copyright (c) 2016 Vladimir Kharlampidi. **MIT License**. PARABOLA's interface icon set (`flutter_ui/lib/icons/parabola_icons.dart`); the package's licence ships with the app's Flutter licence notices.

---

## 4. NASA Public-Domain Astronomical Imagery (`flutter_ui/assets/knowledge/nasa/`)

Except `jupiter.jpg` (CC BY, see table), NASA imagery, visualizations, and scientific reference photographs are not protected by copyright (17 U.S.C. § 105 / NASA Media Usage Guidelines) and are used with mission/instrument credit only (without implying endorsement):

| Asset | NASA Media ID | Mission / Credit |
| :--- | :--- | :--- |
| `sun.jpg` | `PIA17669` | NASA / Solar Dynamics Observatory (SDO) / AIA |
| `moon.jpg` | `GSFC_20171208_Archive_e000868` | NASA / Goddard Space Flight Center / LRO |
| `mercury.jpg` | `PIA15162` | NASA / Johns Hopkins APL / Carnegie Inst. of Washington |
| `venus.jpg` | `PIA00271` | NASA / JPL-Caltech / Magellan |
| `earth.jpg` | `AS17-148-22727` | NASA / Apollo 17 Crew |
| `mars.jpg` | `PIA00407` | NASA / JPL-Caltech / MSSS |
| `jupiter.jpg` | `PIA22946` | Enhanced image by Kevin M. Gill (**CC BY**), based on images courtesy of NASA/JPL-Caltech/SwRI/MSSS; resized for this app. *Not public domain.* |
| `saturn.jpg` | `PIA11141` | NASA / JPL-Caltech / Space Science Institute |
| `uranus.jpg` | `PIA18182` | NASA / JPL-Caltech / Voyager 2 |
| `neptune.jpg` | `PIA01492` | NASA / JPL / Voyager 2 |
| `pluto.jpg` | `PIA19952` | NASA / JHUAPL / SwRI / New Horizons |
| `minor_body.jpg` | `PIA21906` | NASA / JPL-Caltech / Dawn Mission |
| `galactic_center.jpg` | `PIA12348` | NASA / JPL-Caltech / ESA / CXC / STScI (Hubble + Spitzer + Chandra) |
| `solar_eclipse.jpg` | `AFRC2017-0233-009` | NASA / Carla Thomas (Armstrong Flight Research Center) |
| `lunar_eclipse.jpg` | `MAF_20250314_BloodMoonEclipse01` | NASA / Michoud Assembly Facility |
| `deep_sky.jpg` | `PIA15415` | NASA / JPL-Caltech / GALEX (Cygnus Loop Supernova Remnant) |

---

## 4a. Night-Sky Chart Wallpapers (`flutter_ui/assets/wallpapers/`)

Eight night-sky photographs taken in U.S. national parks and wildlife refuges by
National Park Service and U.S. Fish & Wildlife Service staff. As works of the U.S.
federal government they are in the public domain (17 U.S.C. 105). Per-file titles,
credits and source pages: `flutter_ui/assets/licenses/wallpapers.txt`.

## 4b. PARABOLA Sky for Apple Vision Pro (`visionos/ParabolaSky/`)

Not part of the Flutter app's packages.

| Asset | Source | Credit |
| :--- | :--- | :--- |
| `milkyway-0.jpg`, `milkyway-1.jpg` | Deep Star Maps 2020 (`milkyway_2020_8k`), https://svs.gsfc.nasa.gov/4851 | NASA/Goddard Space Flight Center Scientific Visualization Studio. Gaia DR2: ESA/Gaia/DPAC. Converted and split in two. |
| `moon.jpg` | CGI Moon Kit (`lroc_color_poles_2k`), https://svs.gsfc.nasa.gov/4720 | NASA's Scientific Visualization Studio / LRO |
| `stars.dat` | Yale Bright Star Catalogue, 5th Revised Ed. (1991) | D. Hoffleit and W. H. Warren Jr., Yale University Observatory. Position, magnitude and colour of 8,404 stars. |

## 5. Bundled Pre-1929 Public-Domain Classical & Jyotish Library (`flutter_ui/assets/ebooks/`)

All 11 offline EPUB 3 volumes are generated from pre-1929 expired-copyright / U.S. Public Domain English editions via [scripts/build_public_domain_epubs.py](scripts/build_public_domain_epubs.py) with restricted scans excluded:

1. **Claudius Ptolemy (tr. J. M. Ashmand, 1822)** — *Tetrabiblos (Four Books on the Influence of the Stars)* (`ptolemy_tetrabiblos_ashmand_1822.epub`, Internet Archive `ptolemystetrabib00ptol`).
2. **William Lilly (ed. Zadkiel, 1852 H. G. Bohn Edition)** — *An Introduction to Astrology* (`lilly_introduction_astrology_1852.epub`, Harvard / Internet Archive `anintroductiont00zadkgoog`).
3. **Guido Bonatti & Jerome Cardan (tr. Henry Coley / ed. William Lilly, 1676; 1886 reprint)** — *Anima Astrologiae (The Astrologer's Guide)* (`bonatti_lilly_anima_astrologiae_1676.epub`, Internet Archive `astrologersguide00lill`).
4. **Galileo Galilei (tr. Edward Stafford Carlos, 1610 / 1880)** — *Sidereus Nuncius (The Sidereal Messenger)* (`galileo_sidereus_nuncius_1610.epub`, Project Gutenberg / Internet Archive `#46036`).
5. **Sepharial (Walter Gorn Old, ~1913)** — *Astrology: How to Make and Read Your Own Horoscope* (`sepharial_astrology_1920.epub`, Project Gutenberg `#46963`).
6. **Surya-Siddhanta (tr. Rev. Ebenezer Burgess, 1860)** — *Surya-Siddhanta: A Text-Book of Hindu Astronomy* (`surya_siddhanta_burgess_1860.epub`, JAOS Vol. 6 / Internet Archive `in.ernet.dli.2015.96668`).
7. **Varahamihira (tr. N. Chidambaram Iyer, 1885 / 1905)** — *The Brihat Jataka of Varaha Mihira* (`varahamihira_brihat_jataka_1885.epub`, Internet Archive `brihatjataka00varaiala`).
8. **Varahamihira (tr. N. Chidambaram Iyer, 1884)** — *The Brihat Samhita of Varaha Mihira* (`varahamihira_brihat_samhita_1884.epub`, Internet Archive `bihatsahitvarah00iyergoog`).
9. **W. Brennand (1896)** — *Hindu Astronomy* (`brennand_hindu_astronomy_1896.epub`, Internet Archive `hinduastronomy00brenuoft`).
10. **Richard Hinckley Allen (1899)** — *Star-Names and Their Meanings* (`allen_star_names_1899.epub`, Internet Archive `starnamesandthe00allegoog`).
11. **Simon Newcomb (1906)** — *A Compendium of Spherical Astronomy* (`newcomb_spherical_astronomy_1906.epub`, Internet Archive `compendiumofsphe00newcrich`).

---

## 6. Open-Source Rust & Flutter/Dart Dependencies

All direct Rust dependencies in [Cargo.toml](Cargo.toml), [apheliond/Cargo.toml](apheliond/Cargo.toml), and [core/LaminarOne/Cargo.toml](core/LaminarOne/Cargo.toml) (`anyhow`, `argon2`, `blake3`, `chacha20poly1305`, `chrono`, `chrono-tz`, `clap`, `env_logger`, `flate2`, `getrandom`, `image`, `log`, `qrcode`, `rayon`, `rmp-serde`, `rqrr`, `serde`, `serde_json`, `tokio`, `toml`, `zeroize`) and Flutter/Dart/Android packages (`flutter`, `ffi`, `flutter_svg`, `flutter_test`, `flutter_lints`, plus Android ZXing `com.google.zxing:core`) are licensed under **Apache-2.0-compatible** permissive terms (**MIT**, **Apache-2.0**, **BSD-3-Clause**, **CC0-1.0**, and **Unlicense**), with exact transitive dependency lockfiles pinned in [Cargo.lock](Cargo.lock) and [flutter_ui/pubspec.lock](flutter_ui/pubspec.lock).

See also [`LICENSE`](LICENSE), [`NOTICE`](NOTICE), and [`MONONOKI-OFL-LICENSE.txt`](MONONOKI-OFL-LICENSE.txt).
