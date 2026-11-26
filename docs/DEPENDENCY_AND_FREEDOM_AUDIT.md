# PARABOLA — Dependency, Reuse & Software-Freedom Audit (Phase 0)

**Authority Reference:** Strict GNU Free Software Philosophy — the Four Freedoms (0: Run, 1: Study/Modify, 2: Redistribute, 3: Improve/Share), strong network copyleft (`AGPL-3.0-or-later`), zero non-free dependencies, zero SaaS/cloud/telemetry/DRM/artificial restrictions, user autonomy, deterministic offline reproducibility, and minimal bloat, using Richard Stallman's published software-freedom writings as the doctrinal benchmark.  
**Audit Scope:** Complete read-only audit of PARABOLA's Rust workspace manifests, C/ephemeris core, Flutter/Android dependencies, data vault formats, distribution pipelines, and 4-layer reuse architecture prior to Phase 1 implementation.

---

## 1. Existing Architecture Reuse Doctrine (No-Rewrite Enforcement)

PARABOLA is already an optimized, offline-first, deterministic four-layer system (`AGENTS.md`):
1. **Core (`core_rust_rewrite/LaminarOne` + `src/`):** Vendored Swiss Ephemeris `2.10.03` + embedded JPL `DE441` (`105 MB`), 6-stage pure-Rust 3×3 orthogonal `laminar_one::sidereal` engine, thread-local caches, Rayon parallelism, `analysis.rs`, `dasha.rs`, `lots.rs`, `arabic_parts.rs`, `zr.rs`, `timeline.rs`, `patterns.rs`, `script.rs`, `phenomena.rs`, `fixed_stars.rs`, `lunations.rs`, `knowledge*.rs`, `cases.rs`, `ui_theme.rs`.
2. **Daemon & Intent Bus (`apheliond` + `src/intent.rs`):** Every pure computation and vault action is exposed as a typed `Command`/`CommandResult` wrapped in `dispatch_intent_traced` with flight-recorder telemetry (`FLIGHT_RECORDER`) and Unix-socket IPC.
3. **Standalone CLI (`src/cli.rs`, `src/*_cli.rs`):** Full 1:1 offline parity with the GUI (`--json` and human-readable outputs), serving as an automated scripting interface and desktop fallback.
4. **Modular GUI & Frozen C-ABI FFI (`flutter_ui/` + `src/ffi.rs`):** Strict **14-symbol** C-ABI surface in `src/ffi.rs` (`free_parabola_string`, `get_body_name`, `get_default_body_ids`, `resolve_local_datetime_json`, `init_astrology_engine`, `get_chart_planets_batch`, `get_chart_houses_batch`, `get_city_coordinates`, `find_planet_ingress`, `get_zr_periods_json`, `get_zr_subperiods_json`, `get_acg_lines_json`, `get_lunations_json`, `dispatch_intent_json`). All Phase 1–8 capabilities route exclusively through `dispatch_intent_json` so the C-ABI surface remains frozen at 14 symbols and zero astrological math is duplicated in Dart.

---

## 2. Complete Dependency & Licensing Audit

### 2.1 Workspace License & Copyleft Integrity
- **Root License:** `LICENSE` is verbatim **GNU Affero General Public License v3.0 (AGPL-3.0)**.
- **Crate Manifests:** All three workspace crates declare `edition = "2024"` and `license = "AGPL-3.0-or-later"`:
  - `Cargo.toml` (`parabola_cli` / lib `parabola`, `v1.0.0`, `["lib", "staticlib", "cdylib"]`)
  - `core_rust_rewrite/LaminarOne/Cargo.toml` (`laminar_one`, `v0.1.0`, `["cdylib", "staticlib", "rlib"]`)
  - `apheliond/Cargo.toml` (`apheliond`, `v1.0.0`)
- **Distribution Metadata:** F-Droid (`fdroid/org.deptoftheunseen.PARABOLA.yml`), Flatpak (`packaging/flatpak/org.deptoftheunseen.PARABOLA.yml`), and Snap (`snap/snapcraft.yaml`) declare `AGPL-3.0-or-later`.

### 2.2 Direct Rust Workspace Dependency Inventory

| Crate | Dependency | Version & Features | Upstream License | AGPL-3.0+ Compatible |
| :--- | :--- | :--- | :--- | :---: |
| `parabola_cli` | `argon2` | `0.5` | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `blake3` | `1.8.2` | CC0-1.0 OR Apache-2.0 OR Apache-2.0-LLVM | Yes |
| `parabola_cli` | `chacha20poly1305` | `0.10` | Apache-2.0 OR MIT | Yes |
| `parabola_cli` | `chrono` | `0.4.42` (`serde`) | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `chrono-tz` | `0.10` | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `clap` | `4.5.52` (`derive`) | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `flate2` | `1.0` (`default-features=false`, `rust_backend`) | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `getrandom` | `0.2` | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `image` | `0.25` (`default-features=false`, `png,jpeg,webp`) | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `laminar_one` | path `core_rust_rewrite/LaminarOne` | AGPL-3.0-or-later | Yes |
| `parabola_cli` | `qrcode` | `0.14` (`default-features=false`) | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `rayon` | `1.10.0` | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `rqrr` | `0.8` | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `serde` | `1` (`derive`) | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `serde_json` | `1.0.145` | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `toml` | `0.9.8` | MIT OR Apache-2.0 | Yes |
| `parabola_cli` | `zeroize` | `1.8` (`derive`) | Apache-2.0 OR MIT | Yes |
| `laminar_one` | `rayon`, `serde` (`derive`), build `cc` (`1.2.46`) | pinned in `Cargo.lock` | MIT OR Apache-2.0 | Yes |
| `apheliond` | `parabola_cli`, `anyhow`, `chrono`, `clap`, `env_logger`, `log`, `rmp-serde`, `serde`, `tokio` | pinned in `Cargo.lock` | MIT / MIT OR Apache-2.0 | Yes |

*(Phase 0 Hygiene Applied: `THIRD_PARTY_NOTICES.md` Section 6 updated to enumerate `argon2`, `chacha20poly1305`, `getrandom`, and `zeroize` alongside the other Rust workspace crates.)*

### 2.3 Vendored C Core, Ephemeris, Geospatial, Font & Literature Assets
- **Swiss Ephemeris `2.10.03`:** Dual-licensed AGPL / Professional; PARABOLA lawfully elects **AGPL-3.0-or-later** with verbatim notices preserved in `LICENSE.TXT` and `THIRD_PARTY_NOTICES.md`, honoring Astrodienst's non-endorsement requirement in all docs and UI strings.
- **JPL DE441 (`ephe_blob.S`):** U.S. government / NASA-JPL public-domain scientific ephemeris (`-13,200 .. +17,191 CE`), packed deterministically via stdlib-only `pack_ephe.py`.
- **GeoNames `cities500` (`location.tsv`):** 32,854 entries, **CC BY 4.0**, rebuilt from plain-text source by root `build.rs` (`PARABOLA_REBUILD_LOCATION_SOA=1` enforced in F-Droid builds).
- **Natural Earth Coastlines (`CC0`), DejaVu Sans & Mononoki Nerd Font (`Bitstream/SIL OFL-1.1`), 16 NASA Images, Sidney Hall Public-Domain Sabian Plates, 11 Pre-1929 Public-Domain EPUB 3 Treatises:** 100% redistributable under Free Software / Public Domain / CC-BY terms.

### 2.4 Flutter / Dart & Android Platform Dependency Audit
- **`flutter_ui/pubspec.yaml`:** Contains strictly `flutter` SDK (BSD-3-Clause) and `ffi: ^2.2.0` (BSD-3-Clause) in runtime dependencies, plus `flutter_test` and `flutter_lints` in dev dependencies. Zero third-party state management, network, ORM, telemetry, or UI frameworks.
- **`flutter_ui/android/app/build.gradle.kts`:** Strictly pure-FOSS with zero AdMob or Google Play Services dependencies, includes only offline `com.google.zxing:core:3.5.3` (Apache-2.0), and refuses release builds without explicit signing configuration or `--unsigned`.
- **Voluntary FOSS Sponsorship (`SupportService` / `src/support.rs`):** Zero ad networks, zero proprietary analytics/telemetry SDKs, and optional Patreon/Ko-fi/Strike/Cash App/GitHub Sponsors links.

### 2.5 Formal Phase 0–8 Dependency Verdict: **ZERO (0) New Third-Party Dependencies**
**APPROVED AT ZERO NEW DEPENDENCIES.** All Phases 1–8 requirements execute natively atop Rust `std`, Dart SDK, and existing workspace crates:
- **Jyotish & Tropical engines:** Pure `f64` / `u64` / `u128` arithmetic, static lookup tables, `rayon`, `serde`, and Swiss Ephemeris routines already compiled in `laminar_one`.
- **Temporal Query Engine:** Extends `src/patterns.rs` + `src/script.rs` (`pscript-v1`) + `IntervalSet` sweep-line algebra.
- **Adaptive UI / Feature Pinning / Universal Search:** Pure Flutter Material widgets + Rust `serde_json` preferences in `src/ui_theme.rs` + local Rust registry ranking.
- **Knowledgebase & Vault:** Static `src/knowledge*.rs` tables + atomic TOML/JSON persistence in `PARABOLA_VAULT`.

### 2.6 Binding Dependency Admission & Veto Rules (Phases 1–8)
Any future proposal to add a dependency is **rejected by default** unless it passes all four gates:
1. **Written RFC** proving Rust `std` / Dart SDK + existing workspace crates cannot implement it cleanly, with binary-size and RAM deltas.
2. **Strict AGPL-3.0-or-Later Compatibility** across all direct and transitive dependencies, plus same-PR `THIRD_PARTY_NOTICES.md` update.
3. **Offline Deterministic Multi-Distro Reproducibility** (`cargo fetch --locked`, `PARABOLA_OFFLINE=1`, `flutter test --no-pub`, zero build-time downloads, F-Droid / Flatpak / Snap `strict` compliance).
4. **Zero Veto Triggers** — Instant rejection of: non-free/source-available/CC-NC/proprietary blobs; telemetry/analytics/crash-reporters; cloud DBs/SaaS backends; generative AI/LLM runtimes or remote endpoints; DRM/paywalls/feature locks; embedded SQL/ORM bloat where flat open files suffice.

---

## 3. Section 3.2 Reuse-vs-Extension Matrix (All 20 Subsystems)

| Subsystem | Exists? | Current Location | What to Reuse | What Needs Extension | What Must Be New | Regression Risks | Perf Impact |
| :--- | :---: | :--- | :--- | :--- | :--- | :--- | :--- |
| **1. Sidereal / Ayanamsa** | **Yes** | `LaminarOne/src/sidereal/`, `src/ops.rs`, `src/sidereal_cli.rs` | 47 `SE_SIDM_*`, `PreparedSiderealTransform` TLS cache, `ScopedSweStateGuard`, `L1SID-v1` fingerprint | Add KP/Pushya/Surya Siddhanta key aliases; fix `analysis.rs:1121` Ketu tropical fallback | Link `SiderealConfig` into `parabola-profile-v1` | Mutating global `swed` state; altering `L1SID-v1` hashes | Negligible |
| **2. Shodashavarga / D150** | **Partial** | `src/dasha.rs:1246`, `vedic_square_chart.dart`, `src/analysis.rs:1220` | North/South square geometry & text/GUI painters; sidereal `AnalyzedPlanet` longitudes | Generalize square renderers from D1-only to any Varga `sign[0..12]` array | `varga_longitude` (`CircleTicks`), D1–D60 + D81/D108/D150 (Equal & Unequal), Vargottama/Pushkara, Birth-Time Sensitivity | Confusing Western harmonic `n*λ` with Parashari vargas; boundary float drift | `< 2 μs`/chart |
| **3. Shadbala / Avasthas** | **No** | (`analysis.rs` coords, `phenomena.rs` disk/elong, `swe_houses_ex2('S')`) | Declination, speed, Sripati cusps, sunrise/sunset, phenomena | Expose Sripati Madhyas (`bhava_madhyas`) & Sandhis on `FullChartAnalysis` | 6-fold Shadbala, Bhava Bala, Vimsopaka (4 schemes), Ishta/Kashta Phala, 4 Avastha families | Unhandled polar sunrise failure; Drik cap conventions | `< 60 μs`/chart |
| **4. Ashtakavarga** | **No** | — | D1 planet & Lagna `0..11` signs | `timeline.rs` Gochar scoring overlay | 7-planet BAV + Lagna BAV, SAV (`= 337`), PAV, Trikona & Ekadhipatya Shodhana, Shodhya Pinda, Kakshyas | Bindu/Rekha terminology inversion; BJ vs BPHS cells | `< 1 μs`/chart |
| **5. Dashas** | **Partial** | `src/dasha.rs`, `src/dasha_cli.rs`, `src/intent.rs` | `DashaYearBasis`, `DashaSeed`, rational subperiods, PyJHora parity suite | `DashaSystem` enum, `ActiveDashaStack` L4/L5 (`sookshma`, `prana`), `timeline.rs` Dasha lens | Ashtottari (108y), Dwisaptati (72y), Shattrimshat (36y), Kalachakra (16 Savya/Apasavya tables + Gatis) | Breaking Vimshottari/Yogini JSON contract or PyJHora vectors; eager L5 OOM | `< 50 μs` lazy |
| **6. Jaimini** | **No** | (`src/zodiac.rs` qualities, `dasha::DashaYearBasis`) | `DashaYearBasis`, sidereal 9-Navagraha subset (`True`/`Mean` nodes) | Dedicated Jaimini Rashi Dasha UI/CLI sharing timeline chrome | Independent `src/jaimini/`: isolated dignities, Swami/Rashi Bala, 7/8 Chara Karakas + ties, Arudhas (with `raw_offset` guard), Rashi Drishti, Argala, Karakamsa/Svamsa, Chara/Narayana/Sthira/Shoola Dashas | Conflating with Parashari Graha Drishti / `traditional_dignity`; Rahu inversion leaked to D9 | `< 100 μs` |
| **7. Yogas** | **No** | (`FullChartAnalysis`, dignities, Shadbala) | Planetary positions, houses, lords | Link Yoga IDs to `kb://` articles & `TemporalQueryEngine` | Deterministic 5-state rule engine (`StrictlySatisfied`, `PartiallySatisfied`, `Modified`, `Cancelled`, `NotSatisfied`) across 13 families + Sambandha + Neecha Bhanga clauses | Reporting cancelled/combust combinations as operative | `< 200 μs` |
| **8. Nakshatra Intelligence** | **Partial** | `src/knowledge_zodiac.rs`, `LaminarOne/models.rs`, `nakshatra_pictograms.dart` | 27 Nakshatras (`NAKSHATRA_METAS`), Padas, pictograms, chart wheel ring | Fix `models.rs:485` `280/3` Pushya float bug; add Yoni/Nadi/Varna/Vashya/Abhijit opt | Navatara Chakra (27-fold), Tara/Chandra Bala, Ashtakoota, Gandanta, Vedha | Mutating 27-element array bounds; Pushya boundary flip | `< 50 μs` |
| **9. Special Lagnas / Upagrahas** | **No** | (`swe_rise_trans`, `lots.rs`, `analysis.rs`) | `AnalyzedLot` point model, `swe_rise_trans`, `FullChartAnalysis` points | Extend chart overlays (`DefaultChartSettings`) & Vedic square labels | BL, HL, GL, VL, SL, IL, PP, 5 Aprakasha Grahas, Gulika & Mandi (3 conventions), Kaal Velas | Wrong sunrise convention (`DiscCenterGeometric` vs `UpperLimbApparent`) | `< 0.5 ms` |
| **10. Panchanga / Muhurta** | **Partial** | `src/lunations.rs`, `src/analysis.rs`, `src/patterns.rs` | `scan_lunations`, `is_moon_void_of_course_with_eph`, `swe_rise_trans` | Generalize Brent root-finder & interval algebra in `patterns.rs` | 5 limbs (Tithi/Vara/Nak/Yoga/Karana + Udaya/Kshaya/Vriddhi), Rahu/Yamaganda/Gulika Kalam, Abhijit, Dur Muhurta, Choghadiya, Hora, Lagna- vs Dhanishtha-Panchaka, Bhadra Vas, Amanta/Purnimanta, 7-activity Muhurta search | Polar latitude panic (`\|φ\| > 66.5°`); silent sunrise convention mismatch | `< 2 ms`/day |
| **11. Varshaphala / Tajika** | **Partial** | `src/knowledge.rs:3038`, `src/arabic_parts.rs`, `find_planet_ingress` | `arabic_parts.rs` evaluator + `DEG_15_CAN`, `find_planet_ingress`, `dasha.rs` | Extend `find_planet_ingress` to exact sidereal Solar Return (`< 1e-6°`); add `LotOffsetRule::TajikaAdd30` & 3 dependent terms in `arabic_parts.rs` | Muntha, Panchadhikari, Panchavargeeya Bala + Egyptian Hadda, Varshesha, 16 Tajika Yogas, 36 Tajika Sahams, Mudda & Patyayini Dashas | Confusing tropical vs sidereal Solar Return (`> 1 day` drift by age 72) | `< 2 ms`/year |
| **12. KP & Prashna** | **Partial** | `LaminarOne/ayanamsha.rs` (`#5`, `#45`), `ops.rs` (`'P'`), `dasha.rs` | KP Ayanamsas, Placidus cusps, Vimshottari `[7,20,6,10,7,18,16,19,17]` | Emit Star/Sub/Sub-Sub lords on planets & cusps via `CircleTicks` rational splits | 249 Sub-Lord & 2193 Sub-Sub-Lord tables (exact sign splits), ABCD Significators, Ruling Planets, 1–249 Horary closed-form RAMC inversion | Truncating L3 sub-sub over split boundary slice instead of full unsplit sub arc | `< 0.5 ms` |
| **13. Tropical Dignities** | **Partial** | `src/analysis.rs:517`, `src/knowledge_zodiac.rs`, `chart_wheel_painter.dart:51` | `SIGN_METAS`, `CHALDEAN_FACE_RULERS`, `phenomena.rs` | Fix `analysis.rs:543` Mercury dignities; promote `_kEgyptianBounds` from Dart to Rust single source of truth | 3 Bounds tables (Egyptian, Ptolemaic-Lilly, Ptolemaic-Critical), Dorothean vs Ptolemaic Triplicity, 5-fold scorer, Mutual Reception, Dispositor Tree, Peregrine, Sect/Hayz, Bonification/Maltreatment | Breaking existing `AnalyzedPlanet.dignity` string field (keep additive!) | `< 50 μs` |
| **14. Master of the Nativity** | **No** | (`lots.rs`, `lunations.rs::prenatal_lunations`) | Lot of Fortune, Prenatal Syzygy, Sect, Planetary Day/Hour via `swe_rise_trans` | Targeted `±32 d` SAN bracket (avoid 400-day full scan) | Ibn Ezra Almuten Figuris (Zoller/Sect/Schoener) & Hellenistic Oikodespotes/Kurios + lens auto-selection | Blending incompatible medieval & Hellenistic methods into one synthetic number | `< 1 ms` |
| **15. Antiscia / Contra-Antiscia** | **No** | (`analysis.rs:1529` Declination parallels) | `AnalyzedPlanet`, `DefaultChartSettings` orb config, wheel painter | Add `include_antiscia` / `antiscia_orb_deg` to `DefaultChartSettings` + `AspectChannel` in `patterns.rs` | `CircleTicks::antiscia` / `contra_antiscia`, orb matching (`1.5°`/`2.5°`), velocity applying/separating, optional bodily-declination check, KB entry | Confusing ecliptic antiscia with true declination parallel when `β != 0` | `< 20 μs` |
| **16. Hellenistic / Medieval / Modern** | **Partial** | `lots.rs`, `arabic_parts.rs`, `zr.rs`, `fixed_stars.rs`, `timeline.rs`, `knowledge.rs` | 7 Lots, 154 Arabic parts, ZR L1–L8, 52 fixed stars, Firdaria tables | Fix `lunations.rs` OOB/eclipse, `analysis.rs:1237` harmonic cusps, `ops.rs:565` hour-24; promote Firdaria/Profections out of `knowledge.rs` | Distributions through Bounds (OBL asc.), Primary Directions (Ptolemy/Naibod/SolarArcRA), Solar/Lunar Returns, Midpoint/Davison Composite, Relocation, Local Space (`+180°` North fix), Progressed Lunations, Uranian 90° dial | Duplicating Firdaria/Profection tables; Local Space S vs N azimuth mixup | `< 5 ms` |
| **17. Temporal Query Engine** | **Partial** | `src/patterns.rs`, `src/script.rs`, `src/timeline.rs`, `src/zr.rs`, `src/dasha.rs` | DE441 bounds, Rayon wave scanner, `pscript-v1` AST & `.pcalc.json` | Replace golden-section/4-level scans with `brent_root_offset`; add predicate AST & `u128` rational ZR/Dasha ticks | `IntervalSet<E>` O(N+M) sweep-line algebra, Smith's-rule lazy pushdown planner, Hermite trajectory spline cache (`< 0.01"` error) | Memory explosion on eager L5 dashas or 30 kyr scans | `<= 1 ms` (30y 5-cond) |
| **18. Adaptive UI / Pinning / Search** | **Partial** | `dashboard_screen.dart`, `src/ui_theme.rs` | Single `DashboardScreen`, `ui_preferences.json`, `pinned_*_ids`, `search_cities` ranking | Add `exposure_level`, `pinned_dashboard_features`, `chart_overlays` (`#[serde(default)]`) to `UiPreferencesStoreFile` | Canonical Rust Feature Registry (`GetFeatureCatalog`, `SearchUniversal`, `PinDashboardFeature`), Advanced Analysis Observatory shell | Building a second Dashboard; gating features by release build instead of user preference | `< 1 ms` |
| **19. Knowledgebase + 12 Houses** | **Yes** | `src/knowledge.rs`, `src/knowledge_zodiac.rs`, `knowledge_cli.rs`, `zodiac_kb_catalog.dart`, `knowledgebase_sheet.dart` | `PROFECTION_HOUSES`, `KnowledgeArticle`, `TraditionFactoid`, cycle step bars, tooltips | Add `"houses"` category & **12 Houses/Bhavas** entries + tooltips (Phase 0); add Phase 1–7 technique articles later | `HouseMeta` (`HOUSE_METAS`), `parse_house_slug_index`, `showHouseTooltipPopover`, future Antiscia/Jyotish/Hellenistic articles | Breaking `kb://` slug resolution or `dhanishta` deep links | Negligible |
| **20. Persistence / Vault** | **Yes** | `src/cases.rs`, `src/vault_crypto.rs`, `src/backup.rs`, `src/ui_theme.rs` | `PARABOLA_VAULT`, `write_atomic`, `PENC1\0`, `.parabola-backup`, `.pcalc.json` | Add `PARABOLA_VAULT/profiles/*.json`, `queries/*.json`, `#[serde(default)]` `calculation_profile_id`; include in `backup.rs` & `lan_sync.rs` | `CalculationProfile` (`parabola-profile-v1`) & `PPROF-v1-<hex>` provenance | Breaking legacy v1.0.0 `.toml`/JSON Vault deserialization | Negligible |

---

## 4. Data Freedom, Offline Autonomy & User-Control Audit

1. **Zero Cloud / Zero Telemetry / Zero Generative AI:** All computations, DE441 ephemeris lookups (`105 MB` embedded binary), GeoNames coordinates, EPUB library (11 volumes), NASA/Sabian artwork, and TOML/JSON Vault records live strictly on the user's device. LAN sync (`src/lan_sync.rs`) is peer-to-peer and disabled by default; cloud OAuth (`directCloudOAuthEnabled`) is `false` by default. Note minor copy cleanup in Phase 7: rename `'Rival files & AI'` in `dashboard_screen.dart:2643` to `'Rival files & local paste'` so users understand `src/rival_import.rs` is 100% offline/non-AI.
2. **Audit Finding — Feature Gate Alignment (`src/ui_theme.rs:22`):** `RELEASE_KNOWLEDGE_LIBRARY_ENABLED` is `false` in `src/ui_theme.rs:22` while `_kReleaseKnowledgeLibraryEnabled` is `true` in `flutter_ui/lib/feature_gates.dart:11`. Documented for cleanup at Phase 1 kickoff (left untouched in Phase 0 so existing `ui_theme` tests stay unchanged until reviewed); `ParabolaFeatureGates` must **never** gate astrological calculation features or Standard/Advanced/Research visibility.
3. **Anti-Gatekeeping Guarantee for Adaptive UI:** `exposure_level` (`standard` | `advanced` | `research`) is solely a visual density filter stored locally in `PARABOLA_VAULT/ui_preferences.json`. Every CLI command, Intent Bus action, Universal Search result, and dashboard pin remains equally unrestricted regardless of active exposure level.

---

## 5. Phase 0 Sign-Off Checklist (Mandatory Before Phase 1 Begins)

1. Zero new third-party dependencies added (`Cargo.toml`, `LaminarOne/Cargo.toml`, `apheliond/Cargo.toml`, `flutter_ui/pubspec.yaml` verified unmodified).
2. `THIRD_PARTY_NOTICES.md` Section 6 updated to cover all workspace crates (**completed in Phase 0**).
3. `src/ffi.rs` C-ABI symbol count remains **strictly 14** (automate check in release readiness verification).
4. Existing Swiss Ephemeris & PyJHora regression baseline green prior to Phase 1 edits.
5. All additive preference/Vault extensions (`DefaultChartSettings`, `UiPreferencesStoreFile`, `CaseChartRecord`, `CalculationProfile`) use `#[serde(default)]` with backward-compatibility tests against v1.0.0 Vault fixtures.
6. `RELEASE_KNOWLEDGE_LIBRARY_ENABLED = true` aligned in `src/ui_theme.rs` during Phase 1 startup, alongside fixing the Phase 0 astronomical/sidereal defects logged in [IMPLEMENTATION_ROADMAP.md](IMPLEMENTATION_ROADMAP.md).
7. F-Droid (`--fdroid`), signed Android APK/AAB, Flatpak, Snap (`strict`), desktop, and standalone CLI builds maintain 100% feature parity and pure-FOSS reproducibility.
