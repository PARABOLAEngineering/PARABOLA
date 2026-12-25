<p align="center">
  <img src="logo.png" alt="PARABOLA Logo" width="128" />
</p>

<h1 align="center">PARABOLA</h1>

<p align="center">
  <strong>Free, Open-Source, High-Speed Astrological Research Suite for Linux, macOS, Windows, Android, iOS &amp; CLI</strong>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Apache%202.0-blue.svg" alt="License: Apache-2.0" /></a>
  <a href="#four-layer-architecture"><img src="https://img.shields.io/badge/Core-Laminar%20One%20DE441%20Clean--Room-7CE0F4.svg" alt="Engine: Laminar One DE441" /></a>
  <a href="#universal-aphelion-intent-bus--cli-parity"><img src="https://img.shields.io/badge/Intent%20Bus-apheliond%20(168%20Commands)-5E8BFF.svg" alt="Intent Bus: apheliond" /></a>
  <a href="#investigative-case-vault-mass-rival-importer--recovery-bin"><img src="https://img.shields.io/badge/Data-100%25%20Local--First%20Vault-34C759.svg" alt="100% Local-First Vault" /></a>
  <a href="#actual-sky-astronomical-astrology-beside-tropical--sidereal"><img src="https://img.shields.io/badge/Zodiacs-Tropical%20%C2%B7%20Sidereal%20%C2%B7%20Actual%20Sky-9B5DE5.svg" alt="Zodiacs: Tropical, Sidereal, Actual Sky" /></a>
</p>

PARABOLA is a ground-up, zero-telemetry astrological research workbench engineered in **Pure Rust (SIMD/Rayon)** and **Flutter**. Built for **seamless Tropical, Sidereal, and Actual Sky (astronomical) astrology in one chart**, multi-chart investigative casework, deep-time astronomical pattern searches (`~13,199 BCE – ~17,191 CE`), classical Hellenistic and Jyotish techniques, spherical astrocartography, 3D sky and heliocentric orbital visualization, web research capture, and offline peer-to-peer sharing — with **no accounts, no cloud lock-in, and full feature parity between the GUI and CLI**.

---

## Table of Contents

- [Screenshots Showcase](#screenshots-showcase)
- [Unique Features & Research Workflow](#unique-features--research-workflow)
  - [Actual Sky: Astronomical Astrology Beside Tropical & Sidereal](#actual-sky-astronomical-astrology-beside-tropical--sidereal)
  - [Browser-Grade Multi-Tab & Desktop Multi-Window Workspace](#browser-grade-multi-tab--desktop-multi-window-workspace)
  - [Clean Natal Wheels, On-Demand Transits & Watch-Hand Winding](#clean-natal-wheels-on-demand-transits--watch-hand-winding)
  - [154 Arabic Parts, 60 Fixed Stars & 36 Decans](#154-arabic-parts-60-fixed-stars--36-decans)
  - [Tradition Depth: 22 House Systems, 47 Ayanamshas, 7-Lot ZR & Sparse Times](#tradition-depth-22-house-systems-47-ayanamshas-7-lot-zr--sparse-times)
  - [3D Astrocartography, Spherical Parans & 3D Planetarium](#3d-astrocartography-spherical-parans--3d-planetarium)
  - [All-Time Deep-Time Pattern Search & Lifecycle Alerts](#all-time-deep-time-pattern-search--lifecycle-alerts)
  - [Investigative Case Vault, Mass Rival Importer & Recovery Bin](#investigative-case-vault-mass-rival-importer--recovery-bin)
  - [Cross-Browser Recon Tool Extension](#cross-browser-recon-tool-extension)
  - [NASA Knowledgebase, Tradition Lenses & Offline Classical Library](#nasa-knowledgebase-tradition-lenses--offline-classical-library)
  - [Themes, Glassmorphism, Here & Now Detection & Accessibility](#themes-glassmorphism-here--now-detection--accessibility)
  - [Offline QR Bundles & BLAKE3-Verified Vault Backups](#offline-qr-bundles--blake3-verified-vault-backups)
- [Technical Achievements & Engineering Highlights](#technical-achievements--engineering-highlights)
  - [Four-Layer Architecture](#four-layer-architecture)
  - [Laminar One Kernel & Embedded JPL DE441](#laminar-one-kernel--embedded-jpl-de441)
  - [Pure-Source Binary City Gazetteer (`location.soa.bin`)](#pure-source-binary-city-gazetteer-locationsoabin)
  - [Universal Aphelion Intent Bus & CLI Parity](#universal-aphelion-intent-bus--cli-parity)
  - [Precession-Strict Research Sidereal Engine](#precession-strict-research-sidereal-engine)
  - [Testing & Release Engineering](#testing--release-engineering)
- [CLI & Intent Quick Reference](#cli--intent-quick-reference)
- [v1.0.0 Scope & Intentionally Gated Features](#v100-scope--intentionally-gated-features)
- [Build, Release Matrix & Ephemeris Profiles](#build-release-matrix--ephemeris-profiles)
- [Sustainability, Sponsorship & Social](#sustainability-sponsorship--social)
- [License & Third-Party Notices](#license--third-party-notices)

---

## Screenshots Showcase

The charts shown are from the example case that comes with the app (Ada Lovelace, 10 December 1815, London).

| Dashboard | Natal chart |
| :---: | :---: |
| ![Dashboard](docs/screenshots/01-dashboard.png)<br><sub>Dashboard: the current sky over your location, your tools and your cases</sub> | ![Natal chart](docs/screenshots/02-natal-chart.png)<br><sub>A natal chart with aspects, each linked to the knowledgebase</sub> |

| Progressions & solar arc | Decans & fixed stars |
| :---: | :---: |
| ![Progressions & solar arc](docs/screenshots/03-progressions.png)<br><sub>Secondary progressions around the natal wheel, with contacts and exact months</sub> | ![Decans & fixed stars](docs/screenshots/04-decans-and-stars.png)<br><sub>Decans with their Chaldean rulers and fixed stars on the wheel</sub> |

| Astrocartography globe | Zodiacal releasing |
| :---: | :---: |
| ![Astrocartography globe](docs/screenshots/05-astrocartography-globe.png)<br><sub>Astrocartography globe: planetary lines, nearest cities and parans</sub> | ![Zodiacal releasing](docs/screenshots/06-zodiacal-releasing.png)<br><sub>Zodiacal releasing from the Lot of Fortune, opened to the second level</sub> |

| Planetarium: night sky | Planetarium: Solar System |
| :---: | :---: |
| ![Planetarium: night sky](docs/screenshots/07-night-sky.png)<br><sub>Planetarium: the evening sky over London on 16 December 2026</sub> | ![Planetarium: Solar System](docs/screenshots/08-solar-system.png)<br><sub>Planetarium: the Solar System on the day Ada Lovelace was born</sub> |

| Sidereal chart & nakshatras | Multi-wheel |
| :---: | :---: |
| ![Sidereal chart & nakshatras](docs/screenshots/09-nakshatras.png)<br><sub>Sidereal chart with the nakshatra ring</sub> | ![Multi-wheel](docs/screenshots/10-multi-wheel.png)<br><sub>Four wheels at once: natal, transits, progressed and solar return</sub> |

| Knowledgebase | Liquid Glass theme |
| :---: | :---: |
| ![Knowledgebase](docs/screenshots/11-knowledgebase.png)<br><sub>Knowledgebase article with NASA imagery and physical data</sub> | ![Liquid Glass theme](docs/screenshots/12-liquid-glass.png)<br><sub>The Liquid Glass theme over one of the bundled wallpapers</sub> |

---

## Unique Features & Research Workflow

### Actual Sky: Astronomical Astrology Beside Tropical & Sidereal
- **Three Zodiacs, One Seamless Workbench**: PARABOLA treats **Actual Sky (astronomical astrology)** as a first-class zodiac choice right beside **Tropical** and **Sidereal** — not a separate app, side table, or stripped-down viewer. Switch Zodiac Mode on the same chart, keep the same bodies, aspects, transits, cases, and vault, or start from the one-click **Actual Sky** chart preset; the choice sits in the same controls as Tropical, the 47 Sidereal ayanamshas, Draconic, and custom offsets.
- **Real Constellations, Not 30° Signs**: In Actual Sky mode, the familiar twelve 30° signs give way to the **88 IAU constellations** (Delporte boundaries, looked up at B1875.0 and precessed to the chart date). Every body is placed in its true constellation from its apparent right ascension and declination, topocentric for the chart's own place, so the Moon and planets can honestly visit Cetus, Orion, Sextans, and beyond.
- **True Sky Geometry**: Aspects and fixed-star conjunctions are computed as **real angular separations across the sky**, not shared ecliptic longitudes. A pannable whole-sky map draws constellation boundaries, figures, and stars, names every catalogue star, and opens its Knowledgebase article directly from the sky.
- **No Hidden Retrofit**: Interpretation and astronomy stay distinct. Actual Sky articles and chart views report what the sky is doing — constellation, boundary proximity, true equatorial coordinates — while Tropical and Sidereal meanings remain where their traditions put them. See [`docs/ACTUAL_SKY_FEASIBILITY.md`](docs/ACTUAL_SKY_FEASIBILITY.md) and [`crates/parabola-astro/src/actual_sky.rs`](crates/parabola-astro/src/actual_sky.rs).

### Browser-Grade Multi-Tab & Desktop Multi-Window Workspace
- **Toggleable Workspace Tabs (`ParabolaWorkspaceShell`)**: Switch seamlessly between classic single-screen navigation and a browser-like multi-tab workspace with pinned tabs, quick tab duplication, and persistent session restoration (`SaveWorkspaceSession`).
- **Split View, Time-Link & 1-Tap Biwheels**: View two charts side by side or link epochs across tabs so winding or scrubbing time in one tab drives linked charts in real time.
- **Desktop Multi-Window Spawning**: Open independent native workspace windows on Linux, macOS, and Windows directly from the UI or via `parabola workspace new-window` (`--new-window` CLI route).

### Clean Natal Wheels, On-Demand Transits & Watch-Hand Winding
- **Natal Clarity First (Transits OFF by Default)**: Natal charts open with clean primary aspects, cusps, and Hermetic lots without an outer transit ring covering the wheel. A single toggle restores the live biwheel transit ring and embedded Timeline Scrubber whenever needed, with persistent behavior configurable in **Chart Defaults**.
- **Context-Aware Embedded Timeline Scrubber**: Scrub smoothly across epochs with visual transit-activity spike strips and expanded tooltips linked directly to the Knowledgebase — defaulting to a calm **±5Y Horizon** for natal/biwheel charts, Full DE441 bounds for live sky/historical charts, and an opt-in multi-decade/century Orbital Cycle Map.
- **Continuous Watch-Hand Winding (`crates/parabola-store/src/winding.rs`)**: Grab and drag any planet directly on the chart wheel using signed unwrapped angular tracking (`WindChartByAngle`) with cached secular rates and exact finger-lock interpolation — moving smoothly through ingresses and retrograde stations without coarse step jumps.

### 154 Arabic Parts, 60 Fixed Stars & 36 Decans
- **Opt-In Arabic Parts Catalog ([`crates/parabola-astro/src/arabic_parts.rs`](crates/parabola-astro/src/arabic_parts.rs))**: Hidden by default to keep new charts uncluttered. Enabling the catalog reveals **154** curated parts — all 7 Hermetic Lots plus traditional medieval and modern planetary/cusp/house-ruler/fixed-degree formulas — with day/night sect polarity modes (`day_night`, `always_day`, `always_night`), full text/category/traditional-only filters, and individual pin buttons (`◇`) to plot only chosen parts onto the chart wheel.
- **Configurable Fixed Stars Catalog ([`crates/parabola-astro/src/fixed_stars.rs`](crates/parabola-astro/src/fixed_stars.rs))**: On by default on new charts (Royal and Behenian stars); includes **60** Hipparcos/ICRS J2000 stars propagated natively through Laminar One `StellarAnchor` precession (`Vondrak2011`) and nutation. Choose presets (`Royal 4`, `Behenian 15`, `Major 30`, `All Stars`), tune conjunction orb (`0.5°–3.0°`), filter to tight conjunctions with natal planets or angles (`ASC`, `MC`, `DSC`, `IC`), and pin favorite stars (`✦`) onto the wheel rim.
- **36 Decans / Faces (`10°` Wheel Sectors & KB Explainer)**: Switch Zodiac Ring Style to **Decans (`10°`)** to render `10°` dividers and subtle classical Chaldean Face glyphs (`♂ ☉ ♀ ☿ ☽ ♄ ♃`), paired with a **What are Decans?** shortcut opening [`kb://traditions/decans-faces`](crates/parabola-store/src/knowledge.rs) explaining both Chaldean Faces and Triplicity / Vedic Drekkana (`D-3`).

### Tradition Depth: 22 House Systems, 47 Ayanamshas, 7-Lot ZR & Sparse Times
- **Calculation Granularity**:
  - **22 House Systems** (`Whole Sign`, `Placidus`, `Koch`, `Equal`, `Porphyry`, `Regiomontanus`, `Campanus`, `Alcabitius`, `Topocentric`, `Meridian`, `Vehlow`, `Horizontal/Azimuth`, `Morinus`, `Krusinski-Pisa-Goelzer`, `APC`, `Sunshine`, `Pullen SD/SR`, `Sripati`, `Carter`, `Equal from MC`, `Whole Sign 0° Aries`).
  - **47 Sidereal Ayanamshas** plus Tropical, Draconic, Custom Zodiac Offsets, harmonics (`H1–H360`), topocentric observer elevation, parallax Moon correction, declination parallel/contra-parallel aspects, Mean/True/Osculating Lilith, Chiron, Pholus, Ceres/Pallas/Juno/Vesta, White Moon Selena, and Uranian Transneptunians.
  - **Actual Sky (astronomical astrology)**: a zodiac choice beside Tropical and Sidereal. Planets stand in the 88 IAU constellations at their true right ascension and declination, seen from the chart's own place; aspects and fixed-star conjunctions are real angles across the sky rather than shared ecliptic longitudes; every catalogue star is named on a pannable map of the whole sky and opens its article.
  - **28 Lunar Mansions**: an optional wheel ring, in equal mansions or by their marker stars, with the Moon's birth mansion, readings, what each favours and warns against, and its talisman lore from the Picatrix, Agrippa and the Arabic sources.
  - **8 Built-In Chart Settings Presets**: *PARABOLA Standard*, *Hellenistic Purist*, *Jyotish / Sidereal*, *Actual Sky*, *Modern Psychological*, *Uranian & Cosmobiology*, *Astronomer Odd Lab*, and *Draconic & Harmonic*.
- **Seven-Lot Hellenistic Zodiacal Releasing (`L1–L8`)**: Fortune, Spirit, Eros, Victory, Necessity, Courage, and Nemesis with sect-aware lot derivation, loosing of the bond detection, culmination indicators, and sub-period drill-down down to `L8`.
- **Sparse, Unknown-Time & Houseless Charts**: Handles `exact_date`, `year_month`, `year_only` (with Year Ephemeris lookup tables), `UNKNOWN` birth times (Noon reference positions overlaid with full-day Moon uncertainty arcs), and missing-location charts cleanly.

### 3D Astrocartography, Spherical Parans & 3D Planetarium
- **Astrocartography & Spherical Parans ([`crates/parabola-base/src/acg.rs`](crates/parabola-base/src/acg.rs))**: Interactive 3D globe and 2D equirectangular map plotting exact spherical `MC`/`IC`/`ASC`/`DSC` curves with antimeridian clipping, city-level orb ranking across the GeoNames gazetteer, and latitude-crossing Paran forensics.
- **Planetarium & Heliocentric Orbits ([`crates/parabola-astro/src/planetarium.rs`](crates/parabola-astro/src/planetarium.rs), [`crates/parabola-astro/src/phenomena.rs`](crates/parabola-astro/src/phenomena.rs))**: Stereographic local sky dome with azimuth/altitude rings, J2000 bright stars and ecliptic guide arcs, interactive 3D heliocentric orbital viewer, and real-time planetary telemetry combining Laminar One clean-room physical ephemerides (`swe_pheno_ut`, `swe_nod_aps_ut`) with IAU / NASA WGCCRE 2015 planetary north-pole axes for visual magnitudes (Mallama–Hilton 2018), illuminated phase fractions, apsides, planetocentric solar longitudes (`L_s`), and planetary seasons.

### All-Time Deep-Time Pattern Search & Lifecycle Alerts
- **Deep-Time Aspect Sieve ([`crates/parabola-store/src/patterns.rs`](crates/parabola-store/src/patterns.rs))**: Search arbitrary planetary aspect configurations, synodic returns, and Moon-phase octants across the full DE441 range (`~13,199 BCE – ~17,191 CE`), find historically similar charts (`ExtractChartPattern`), and save persistent `PatternWatch` lifecycle alerts evaluated automatically at launch.

### Investigative Case Vault, Mass Rival Importer & Recovery Bin
- **100% Local-First Case Vault ([`crates/parabola-store/src/cases.rs`](crates/parabola-store/src/cases.rs))**: Starts with a clean, empty user-owned Vault (`$XDG_DATA_HOME/PARABOLA_VAULT` on Linux, `~/Library/Application Support/PARABOLA_VAULT` on macOS, `%LOCALAPPDATA%\PARABOLA_VAULT` on Windows, app documents on mobile). Organizes natal, partner, event, transit, horary, and year-profile charts inside Cases alongside Markdown notes, saved Zodiacal Releasing timelines, media attachments, and cross-Case move/copy workflows.
- **Universal 12-Format Rival Chart Importer ([`crates/parabola-store/src/rival_import.rs`](crates/parabola-store/src/rival_import.rs))**: Batch-parse and import charts from `chd_binary`, `adb_xml` (AstroDatabank XML), `adb_json`, `qck`, `aaf`, `astrolog_as`, `zet_zbs`, `solarfire_astrogold`, `astro_urls`, `csv_tsv_json`, `parabola_extract_v1`, and `smart_text`.
- **Crash-Safe Atomic Persistence & Recovery Bin ([`crates/parabola-store/src/backup.rs`](crates/parabola-store/src/backup.rs))**: Atomic file writes (`write_atomic`), deletion confirmation dialogs with SnackBar Undo, unsaved-edits `PopScope` guards, up to `50` automatic pre-overwrite `chart_revision` snapshots, and an in-app / CLI **Recovery Bin** (`Backup & Sync` or `parabola backup trash`).

### Cross-Browser Recon Tool Extension
- **Three-Browser MV3 WebExtension ([`browser_extension/`](browser_extension/README.md))**: Packaged for **Chromium** (Chrome, Edge, Brave, Vivaldi, Opera, Arc), **Firefox / LibreWolf**, and **Safari macOS**.
- **1-Keystroke Web-to-Vault Research (`Alt+Shift+R`)**: Clips selected birth data, Rodden ratings, source URLs, page images, `<canvas>` wheels, and full-tab screenshots, resolves cities offline via the Aphelion Native Messaging host (`science.deptoftheunseen.parabola.recon`), persists locally in extension storage/IndexedDB to prevent data loss, and syncs idempotently directly into PARABOLA Desktop Cases (`SaveReconDossier`) or exports standalone `.parabola` dossiers.

### NASA Knowledgebase, Tradition Lenses & Offline Classical Library
- **NASA-Grounded Knowledgebase ([`crates/parabola-store/src/knowledge.rs`](crates/parabola-store/src/knowledge.rs))**: Ships **67** built-in reference articles plus **121** dynamically generated *Years of Life (`Age 0–120`)* Profection/Firdaria/Transit dossiers, enriched with **16** bundled NASA public-domain photographs and astronomical telemetry tables.
- **Tradition Lenses & User Contributions**: Filter factoids and terminology interactively across traditions (*Astronomy, Hellenistic, Medieval, Vedic, Modern, Uranian*, etc.), or write custom Knowledgebase articles and attach custom factoids persisted inside `PARABOLA_VAULT` and included in backups.
- **11 Offline Classical & Jyotish Books (`flutter_ui/assets/ebooks/`)**: Validated public-domain pre-1929 EPUB 3 editions opened natively in your OS reader: Ptolemy's *Tetrabiblos*, Lilly's *Christian / Introduction to Astrology (1852 Bohn)*, Bonatti & Lilly (*Anima Astrologiae 1676*), Galileo (*Sidereus Nuncius 1610*), Sepharial, Burgess' *Surya-Siddhanta (1860)*, Varahamihira's *Brihat Jataka (1885)* & *Brihat Samhita (1884)*, Brennand's *Hindu Astronomy (1896)*, Allen's *Star Names (1899)*, and Newcomb's *Compendium of Spherical Astronomy (1906)*.

### Themes, Glassmorphism, Here & Now Detection & Accessibility
- **8 Built-In WCAG AA/AAA Audited Themes ([`crates/parabola-store/src/ui_theme.rs`](crates/parabola-store/src/ui_theme.rs))**: *Cupertino Midnight*, *Cupertino Daylight*, *Liquid Glass* (translucent specular glass wheel & chrome), *Frosted Glass* (`BackdropFilter` blur cards), *Neon Terminal* (crisp emerald `#00FF66` matrix aesthetic), *Obsidian Classic*, *Okabe–Ito Colorblind Safe*, and *WCAG AAA High Contrast*, alongside a Custom Theme JSON editor with live contrast auditing and custom space/photo chart wallpapers.
- **Native "Here & Now" Location Defaults**: Detects local coordinates via OS-native providers (macOS/iOS CoreLocation, Android `LocationManager`, Windows `GeoCoordinateWatcher`, Linux `where-am-i` + GeoNames/tzdata resolution) to anchor the Dashboard's live sky, prefill first-run Investigator setup, and prefill new Cases — while charts created inside an existing Case smartly inherit that Case's most recent chart location.
- **First-Class Accessibility (`crates/parabola-store/src/accessibility.rs`)**: Screen-reader astrological chart narration (`parabola a11y narrate`), geometric aspect dash patterns on the wheel, and 12-hour clock-face wheel position announcements.

### Offline QR Bundles & BLAKE3-Verified Vault Backups
- **Offline P2P Chart & Case Sharing (`crates/parabola-store/src/share.rs`)**: `flate2`-compressed, BLAKE3-checksummed URIs (`parabola://v1/c/...` and animated multipart `parabola://v1/p/...`) rendered across 6 shareable visual QR themes, native mobile camera QR scanning, and portable `.parabola` bundle files for AirDrop / Quick Share.
- **Tamper-Evident Vault Snapshots**: Create, inspect, dry-run, and restore `.parabola-backup` archives carrying BLAKE3 manifests (cases, charts, revisions, notes, ZR pages, media, custom themes, pattern watches, and KB contributions) with Apple iCloud & Android SAF / synced-folder export.

---

## Technical Achievements & Engineering Highlights

### Four-Layer Architecture

```mermaid
flowchart TB
    GUI["<b>Layer 4 · Modular Cross-Platform GUI</b><br/>Flutter (Linux, macOS, Windows, Android, iOS)<br/><i>Direct C-ABI Dart FFI + Multi-Tab Workspace + Platform Channels</i>"]
    EXT["<b>Browser Recon Extension</b><br/>MV3 WebExtension (Chromium, Firefox, Safari)<br/><i>Native Messaging Host</i>"]
    CLI["<b>Layer 3 · Standalone &amp; Fallback Rust CLI</b><br/>parabola / parabola_cli<br/><i>100% Feature Parity + Interactive &amp; Scriptable Modes</i>"]
    DAEMON["<b>Layer 2 · Aphelion Daemon &amp; Intent Bus</b><br/>apheliond + src/intent.rs<br/><i>168 String DSL &amp; JSON Commands + Flight Recorder</i>"]
    CORE["<b>Layer 1 · Laminar One Clean-Room Computational Core</b><br/>Pure-Rust SIMD (AVX2+FMA / NEON) + Rayon Parallelism<br/><i>PARABOLA-CZ-01 Compressed DE441/AST300 Blob + TLS Cache + Location SOA</i>"]

    GUI --> DAEMON
    CLI --> DAEMON
    EXT --> DAEMON
    DAEMON --> CORE
    GUI -. direct in-process FFI fallback .-> CORE
```

Every computation and workflow in PARABOLA is designed around strict separation of concerns (`AGENTS.md`): computation lives in **Laminar One**, orchestration and state safety in the **Aphelion Intent Bus**, full parity fallback in the **Rust CLI**, and expressive visualization in the **Flutter GUI**.

### Laminar One Clean-Room Kernel & Compressed `PARABOLA-CZ-01` DE441
- **Pure-Rust Ephemeris Core (`Apache-2.0`)**: Located in [`core/LaminarOne/`](core/LaminarOne/), Laminar One is a pure-Rust ephemeris engine built on published IAU 2006/2000A / Vondrák 2011 standards and public-domain NASA/JPL DE441 & NAIF CODES ephemerides, with a `swe_*`-compatible API for interoperability and zero third-party C or copyleft dependencies. It ships no third-party ephemeris data or binaries; some modules were first written by a contributor who had read Swiss Ephemeris source and await independent clean-room review (see [`NOTICE`](NOTICE) and [`docs/PROVENANCE.md`](docs/PROVENANCE.md)). It offers AVX2+FMA / NEON SIMD Clenshaw evaluation (`simd_cheb.rs`), lock-free cache (`cache.rs`), and 14-export C ABI parity.
- **Patent-Free `PARABOLA-CZ-01` ("Laminar-CZ") Compression**: Compresses the full `1,010.5 MiB` ephemeris blob down via clean-room Keplerian/harmonic carriers, integer $C^2$/Q14 AR(2) boundary prediction, and adaptive Golomb-Rice superframes (`~23 MiB` mobile / `~50–56 MiB` historical / `full` deep-time profiles) with `<= 0.4 mas` geocentric DE441 fidelity within 3,000 years of today (`<= 1 mas` in deep time) and automatic `moseph` fallback outside mobile/historical spans.
- **Zero-File Embedded or Mapped Ephemeris (`ephe_blob.bin`)**: Packs DE441, SB441, and AST300 directly into `ephe_blob.bin` (`mmap`-backed for instant startup on desktop and mobile) with seamless analytical Moshier fallback outside profile bounds.

### Pure-Source Binary City Gazetteer (`location.soa.bin`)
- **Reproducible Clean-Tree Builds**: [`crates/parabola-base/build.rs`](crates/parabola-base/build.rs) compiles the `32,854`-entry plain-text GeoNames dataset (`location.tsv`) directly into a Structure-of-Arrays binary lookup index (`location.soa.bin`) whenever the binary index is absent or `PARABOLA_REBUILD_LOCATION_SOA=1` is set — delivering instant offline city search with zero precompiled opaque binary dependencies.

### Universal Aphelion Intent Bus & CLI Parity
- **168 Unified Command Intents (`src/intent.rs`)**: Every application action — from chart calculation, continuous watch-hand winding, Arabic Parts, and Fixed Stars to Knowledgebase contributions, multi-tab workspace sync, theme auditing, and Vault Recovery Bin operations — is modeled as a strongly typed Rust `Command` / `CommandResult` reachable via JSON IPC, human-friendly single-string DSL (`"GetFixedStars(2451545.0, 40.71, -74.01, \"W\")"`), Dart FFI (`ParabolaBridge.dispatchIntent`), Unix domain socket (`apheliond`), Native Messaging, and `parabola intent`.

### Precession-Strict Research Sidereal Engine
- **Modular Reference Frame & Precession Pipeline (`LaminarOne/src/sidereal/`)**: Separates **`PrecessionModel`** (`Vondrak2011` valid ±200 millennia, `Iau2006`, `Iau2000`, `LegacyIau1976`, `Laskar1986`, custom polynomials), **`NutationModel`** (`Iau2000A`, `Iau2000B`, `Iau1980`, `None`), **`ReferenceFrame`** (`EclipticOfDate`, `MeanEclipticOfDate`, `J2000`, `B1950`, `FixedEpoch`, `SolarSystemInvariable`, `ExperimentalInstantaneousInvariable`, `Galactic`), and `28` core `Ayanamsha` anchors (including True Chitrapaksha, True Revati, True Pushya, True Mula, and Galactic Center) alongside strict model-compatibility and deep-time extrapolation diagnostics.

### Testing & Release Engineering
- **NASA/JPL & Legacy Parity Suite ([`parity_bench/`](parity_bench/parity_bench.rs))**: Automated benchmark & regression gate verifying clean-room Laminar One against NASA JPL Horizons reference vectors (`DE441`, `SB441`, `AST300`), multi-threaded concurrency, and full workspace tests.
- **Responsive Flutter Verification**: `150` automated Flutter unit & widget tests validating charts, overlays, themes, multi-tab workspaces, location detection, accessibility semantics, and `0`-overflow responsive layouts at both `360x800` (mobile) and `1280x800` (desktop).
- **Pure-FOSS Supply-Chain Hygiene**: Google-free Android build ([`scripts/build_android_apk.sh`](scripts/build_android_apk.sh) `--fdroid`, [`scripts/verify_release_readiness.sh`](scripts/verify_release_readiness.sh)) guarantees the default tree has no Google Mobile Ads / GMS dependency, hardens `network_security_config.xml`, and enforces clean empty-Vault builds across all CI workflows. Optional store editions add AdMob **only** through a build-time overlay that is applied and reverted by [`scripts/apply_store_edition.sh`](scripts/apply_store_edition.sh); see [`editions/store/README.md`](editions/store/README.md).

---

## CLI & Intent Quick Reference

```bash
# ── Arabic Parts & Fixed Stars ───────────────────────────────────────────────
parabola parts list --traditional-only --json
parabola parts compute --jd 2451545.0 --lat 40.7128 --lon=-74.006 --query Fortune --json
parabola stars list --catalog royal_4 --json
parabola stars compute --jd 2451545.0 --lat 40.7128 --lon=-74.006 --catalog behenian_15 --json

# ── Knowledgebase, Classical Library & Decans ────────────────────────────────
parabola kb list --search decan
parabola kb show kb://traditions/decans-faces
parabola kb phenomena --jd 2461213.0 --json
parabola kb books

# ── Deep-Time Pattern Search, Sidereal Lab & Winding ─────────────────────────
parabola sidereal list
parabola sidereal inspect --jd 2451545.0 --ayanamsha lahiri --preset deep_time_vondrak2011
parabola wind --jd 2451545.0 --planet 0 --delta 30.0 --lat 40.7128 --lon=-74.006

# ── Workspace, Recovery Bin, Intent Bus & Browser Recon Host ─────────────────
parabola workspace status
parabola backup trash
parabola recon install-host
parabola intent 'ListArabicPartsCatalog(query="Fortune", traditional_only=true)'
```

> Note: Pass negative latitudes or longitudes with `=` (for example `--lon=-74.006`) so CLI flag parsing does not treat a leading minus sign as an option flag.

---

## v1.0.0 Scope & Intentionally Gated Features

To keep the `v1.0.0` release strictly rock-solid, experimental or post-1.0 integrations are **compiled behind release gates** ([`ParabolaFeatureGates`](flutter_ui/lib/feature_gates.dart)) or Developer Options:

- **TV / Second-Screen Casting** (`castingEnabled = false`) — Disabled until cross-platform media/receiver discovery polish completes.
- **Planetarium AR Camera Mode** (`arSkyCameraEnabled = false`) — Hidden until compass declination calibration & camera resume hardening complete.
- **Messaging Stickers & Keyboard Packs** (`messagingStickersEnabled = false`) — Native staging framework is in place for a future iMessage / Gboard sticker pack update.
- **Direct Google Drive OAuth PKCE API** (`directCloudOAuthEnabled = false`) — Hidden when no OAuth client ID is supplied at build time; offline `.parabola-backup` file export/import and Android SAF / synced cloud folders remain 100% available.
- **Developer Options** (`developerOptionsEnabled = false` by default) — Raw Aphelion Daemon console & diagnostics are tucked away behind Settings → Developer Options so everyday chart workflows stay clean.

---

## Build, Release Matrix & Ephemeris Profiles

### Prerequisites
- **Rust** toolchain (`1.85+` for Edition 2024 crates)
- **Flutter SDK** (`3.19+`) with target platform toolchains
- **Clang / C++ linker toolchain** (for Flutter desktop/Android NDK packaging; `LaminarOne` itself is pure Rust)
- **Rust build tool** — `cargo`, or `blaze` for faster incremental/clean builds. Every script and `scripts/rust_tool.sh` prefers `blaze` when it is on `PATH` and falls back to `cargo` automatically (force cargo with `PARABOLA_FORCE_CARGO=1`).
- **Nix (optional)** — `nix develop` provides the Rust, C/FFI, Python and asset toolchain on Linux and macOS

### 1. Clean-Room Parity Verification & Standalone CLI
Run the workspace test suite and `parity_bench` verification against NASA JPL Horizons reference vectors, multi-threaded DE441 cache concurrency, and CLI workflows:
```bash
# Run full pure-Rust clean-room workspace tests
PARABOLA_EMBED_EPHE=0 ./scripts/rust_tool.sh test --workspace

# Build release native core, CLI, and Aphelion daemon
./scripts/rust_tool.sh build --release --workspace

# Launch interactive CLI or execute intents directly
cargo run --release --bin parabola -- intent 'GetSupportLinks'

# Optional: run Aphelion background daemon
cargo run --release -p apheliond
```

### Prebuilt GitHub Releases & Platform Status
Tagging `v*` triggers [`.github/workflows/release.yml`](.github/workflows/release.yml) to run clean-room verification, build empty-Vault release artifacts for every platform, and put them in a **draft** release. A platform that fails is left out and named in the notes. Publish the draft on GitHub when it looks right; that also starts the Snap Store and Flathub jobs:

| Platform | Artifact(s) | Status |
| :--- | :--- | :--- |
| **Linux x64** | `PARABOLA-linux-x64.tar.xz`, `PARABOLA-cli-linux-x64.tar.xz` | **Tested** |
| **Android (Pure-FOSS, Google-free)** | `science.deptoftheunseen.parabola-fdroid-*.apk` (`arm64-v8a`, `armeabi-v7a`, `x86_64`) | **Tested** |
| **Android Play + ChromeOS** | `PARABOLA-play-<version>-release.aab` (`arm64-v8a` phones, `x86_64` Chromebooks) | **CI-built — upload to Play Console** |
| **Windows x64** | `PARABOLA-Windows-x64-Portable.zip`, `PARABOLA-Windows-x64-Store.msix` | **CI-built — currently untested on physical hardware** |
| **macOS** | `PARABOLA-macos-universal.zip` (notarized when Apple secrets exist) | **CI-built — currently untested on physical hardware** |
| **iOS (Unsigned IPA)** | `PARABOLA-ios-arm64-unsigned.ipa` (AltStore / TrollStore) | **CI-built — currently untested on physical hardware** |

### 2. Linux Desktop
```bash
./scripts/rust_tool.sh build --release
cd flutter_ui && flutter test --no-pub && flutter build linux --release
./build/linux/x64/release/bundle/flutter_ui
```

### 3. Android (`science.deptoftheunseen.parabola`)
Builds `libparabola.so` for `armeabi-v7a`, `arm64-v8a`, and `x86_64` via Android NDK and outputs APKs under application ID `science.deptoftheunseen.parabola`:
```bash
# Signed pure-FOSS Android split APKs:
./scripts/build_android_apk.sh

# Pure-FOSS unsigned Google-free build (`--fdroid` = no Google Play Services):
./scripts/build_android_apk.sh --fdroid --unsigned --abis arm64-v8a

# Google Play AAB for phones and Chromebooks (arm64 + x86_64):
./scripts/build_android_apk.sh --play --unsigned

# Or choose a smaller ephemeris span:
./scripts/build_android_apk.sh --fdroid --profile modern

# Verify release compliance + audit built APK:
./scripts/verify_release_readiness.sh --apk dist/fdroid/science.deptoftheunseen.parabola-fdroid-arm64-v8a-release.apk
```
Store listing text and assets live in [`fastlane/metadata/android/en-US/`](fastlane/metadata/android/en-US/title.txt). The Play AAB reuses that listing for phones and Chromebooks.

### 4. iOS & macOS *(Currently Untested on Hardware)*
GitHub Actions builds clean macOS `.zip` (`build-macos`) and unsigned iOS `.ipa` (`build-ios`) artifacts automatically on release tags, though **Windows, macOS, and iOS CI builds are currently untested on physical devices**. See [`IOS_RELEASE.md`](IOS_RELEASE.md) for Xcode Run Script wiring and App Store / sideload details:
```bash
./scripts/build_ios_release.sh --unsigned-ipa
./scripts/build_macos_release.sh --zip
# Developer ID signing + Apple notary service (credentials via environment).
# Import a Developer ID Application .p12 into a temporary keychain; the identity
# is auto-detected unless PARABOLA_MACOS_SIGN_IDENTITY is provided. Locally you
# may set PARABOLA_MACOS_CERT_P12_PATH instead of the base64 value.
PARABOLA_MACOS_CERT_P12_BASE64="$(base64 < developer_id_application.p12)" \
PARABOLA_MACOS_CERT_PASSWORD='…' \
PARABOLA_APPLE_ID='…' PARABOLA_APPLE_TEAM_ID='…' \
PARABOLA_APPLE_APP_PASSWORD='…' \
  ./scripts/build_macos_release.sh --zip --notarize
```

### 5. Windows (`.exe` GUI, Portable `.zip`, & Microsoft Store `.msix`) *(Currently Untested on Hardware)*
See [`WINDOWS_RELEASE.md`](WINDOWS_RELEASE.md) for Windows 10/11 toolchain setup (**Windows CI builds are currently untested on physical Windows hardware**). On Linux, `zig` cross-compiles `parabola.dll` + `parabola_cli.exe`; bundling the full Flutter desktop `.exe` GUI runs on Windows 10/11 (Visual Studio 2022 C++ workload + Flutter SDK):
```bash
# On Linux host (stages flutter_ui/windows/prebuilt/x64/parabola.dll & dist/windows-x64-core/):
./scripts/cross_build_windows_core.sh
```
```powershell
# On Windows 10/11:
powershell -ExecutionPolicy Bypass -File scripts\build_windows.ps1   # Finds your SDKs, then builds the portable ZIP (-CheckOnly just lists them)
.\scripts\build_windows_release.ps1         # Same build when every tool is already on PATH
.\scripts\build_windows_release.ps1 -Msix   # Signed or sideloadable .msix bundle
# Microsoft Store submission (sign with the store certificate):
.\scripts\build_windows_release.ps1 -Msix -CertPfxPath .\store.pfx -CertPassword '…' -VersionQuad 1.0.0.0
```

Full artifact/version/secret matrix: [`docs/RELEASE_READINESS.md`](docs/RELEASE_READINESS.md). Optional store editions (AdMob on mobile, house placements on desktop) are applied and reverted by [`scripts/apply_store_edition.sh`](scripts/apply_store_edition.sh); see [`editions/store/README.md`](editions/store/README.md). Ads are opt-in in every store build; the FOSS build has no ad code.

### 6. Browser Recon WebExtension ([`browser_extension/`](browser_extension/README.md))
```bash
python3 browser_extension/scripts/generate_icons.py
node browser_extension/build.mjs
```
Produces MV3 packages for Chromium (`browser_extension/dist/chromium/`), Firefox (`browser_extension/dist/firefox/`), and Safari (`browser_extension/dist/safari/`), paired with `./target/release/parabola_cli recon install-host`.

### Ephemeris Blob Size Profiles (`PARABOLA_EPHE_PROFILE`)
| Profile | Coverage | Use Case |
| :--- | :--- | :--- |
| `full` *(default)* | Full JPL DE441 span | Desktop & flagship mobile builds |
| `historical` | Core historical + modern epochs | Compact mobile distributions |
| `modern` | Modern research span | Low-storage / play-size-capped devices |
| `satellites` | External downloadable `ephe_blob.bin` | Minimal binary + runtime expansion pack |

---

## Sustainability, Sponsorship & Social

PARABOLA has **no subscriptions, no accounts, and no locked features**:
- **The free-software build has no ads**: what this repository builds by default, on every platform, contains no ad code, no store telemetry and no tracking libraries.
- **App-store copies can show ads, only if you say yes**: they may offer small sponsor placements, which are off until you turn them on and can be turned off again at any time. Until you say yes, no ad network software starts. [`PRIVACY.md`](PRIVACY.md) says what each ad network receives if you do.
- **Voluntary Sponsorship**: Users can optionally support development from **Support PARABOLA** via Patreon, Ko-fi, Strike, Cash App (`$horrorpunkwizard`), or GitHub Sponsors.

If PARABOLA helps your research or practice, consider sponsoring development:

| Channel | Link / Handle |
| :--- | :--- |
| **Patreon** | [`patreon.com/departmentoftheunseen`](https://patreon.com/departmentoftheunseen) |
| **Ko-fi** | [`ko-fi.com/departmentoftheunseen`](https://ko-fi.com/departmentoftheunseen) |
| **Strike** | [`strike.me/@pumpkinhead`](https://strike.me/@pumpkinhead) |
| **Cash App** | [`$horrorpunkwizard`](https://cash.app/$horrorpunkwizard) |
| **GitHub Sponsors** | *(link to come)* |
| **X (Social)** | [`@deptoftheunseen`](https://x.com/deptoftheunseen) |

---

## License & Third-Party Notices

PARABOLA (clean-room experimental branch) is free software licensed under the **Apache License, Version 2.0** ([`LICENSE`](LICENSE)).
All third-party attributions and preserved notices (including NASA/JPL DE440/DE441 & NAIF CODES `Boris V. Semenov` / `Jim Baer`, GeoNames `CC BY 4.0`, Natural Earth `CC0`, DejaVu, and Mononoki Nerd Font) are documented in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) and [`NOTICE`](NOTICE). See also [`CONTRIBUTING.md`](CONTRIBUTING.md), [`SECURITY.md`](SECURITY.md), and [`CHANGELOG.md`](CHANGELOG.md).
