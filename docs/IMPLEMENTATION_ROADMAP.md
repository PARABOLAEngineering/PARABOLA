# PARABOLA — Master Implementation Roadmap & Phase 0 Gate (Phase 0–8)

**Governance:** Extends PARABOLA's 4-layer architecture (`LaminarOne` → `src/` → `apheliond` Intent Bus → Rust CLI / 14-symbol FFI → Flutter UI) at **zero new external dependencies**.  
**Hard Phase Gate:** **NO Phases 1–8 code begins until the user reviews and approves this Phase 0 package.**

---

## Phase 0: Completed Now (For Review)
- [x] **Codebase Inventory & Reuse Analysis:** 20-subsystem matrix completed across `LaminarOne`, `src/`, `apheliond/`, and `flutter_ui/`.
- [x] **Multi-Agent Expert Consultation (Agents A–H):** Classical Jyotish, Jaimini, Panchanga/Muhurta, Vedic Literature/Sanskrit, Sidereal/Tajika/KP, Astronomy/Tropical, Applied Math, and GNU Software-Freedom & Reuse Authority.
- [x] **All 20 Architecture & Specification Documents** under `docs/` (+ `docs/SIDEREAL_ENGINE.md` cross-links & `THIRD_PARTY_NOTICES.md` crate alignment).
- [x] **12 Houses / Bhavas Knowledgebase (`kb://houses/house-1..12`):** Full Rust + CLI + Flutter + tooltip + test delivery, plus 6 Sanskrit/terminology fixes in `knowledge_zodiac.rs` & `zodiac_kb_catalog.dart`.

---

## Pre-Phase-1 Hygiene & Bug-Fix Queue (Land First Upon Phase 1 Approval)
11 concrete codebase defects uncovered during Phase 0 reconnaissance (all isolated, surgical fixes):
1. `laminar_one::geom` (`CircleTicks` = `898_128_000_000`, `mod_360`, `signed_angle_diff_deg`, `AngleDeg`) fixing:
   - `src/lots.rs:198` & `src/zodiac.rs:107` (`-1e-17 + 360.0 == 360.0` sign index `12` overflow).
   - `LaminarOne/src/sidereal/models.rs:485` (`280.0 / 3.0` Pushya floor bug giving Punarvasu).
   - `src/zodiac.rs:119-136` DMS rounding mismatching `(lon / 30.0).floor()`.
2. `src/analysis.rs:1121–1137`: fix tropical Ketu fallback when `sidereal_config.is_some()`.
3. `src/ops.rs` / `src/analysis.rs`: expose `bhava_madhyas` & `HouseCuspRole` for Sripati `'S'` and Vedic Equal `'V'`; polar Placidus fallback guard (`|φ| > 66.56°`).
4. `src/analysis.rs:543–548`: add Mercury's Exaltation (`15° ♍`), Detriment (`♐`), Fall (`15° ♓`); `:1236–1238` stop multiplying non-WSH cusps on Harmonics.
5. `src/lunations.rs:234, 424` (`is_out_of_bounds` tuple slot + `true_obliquity_deg`) and `:306–357` (`crosses()` wrap + native Besselian eclipse routines).
6. `src/ops.rs:565–600`: fix `jd_to_utc` hour-24 rollover.
7. `LaminarOne/src/sidereal/ayanamsha.rs`: add `kp_new`/`pushya_paksha`/`surya_siddhanta` aliases and fix `:272/:306` Lahiri comment.
8. `LaminarOne/src/sidereal/batch.rs:65`: remove TLS `cache_key()` `Vec` heap allocation.
9. `src/ui_theme.rs:22`: align `RELEASE_KNOWLEDGE_LIBRARY_ENABLED = true` with `feature_gates.dart`.
10. `chart_wheel_painter.dart:51–64`: promote `_kEgyptianBounds` from Dart to Rust core.
11. `src/ffi.rs`: enforce automated CI/script assertion that `pub extern "C" fn` count remains strictly `14`.

---

## Sequenced Implementation Roadmap (Phases 1–8)

| Phase | Subsystems & Key Deliverables | Entry Prerequisites | Mandatory Exit Verification |
| :---: | :--- | :--- | :--- |
| **Phase 1: Shared Sidereal & Geometric Foundation** | Implement `laminar_one::geom` (`CircleTicks`, `varga_longitude`, `brent_root_offset`), fix pre-Phase-1 bugs #1–11, add `parabola-profile-v1` + `PPROF-v1` serialization in `$PARABOLA_VAULT/profiles/`, Nakshatra/Pada exact engine, Sidereal context `FullChartAnalysis` (`'S'`/`'V'` Madhyas, fixed Ketu). | Phase 0 approved | `cargo test --workspace` + edge vectors `T1–T7, T9, T11, T15` + legacy engine parity suite green + backward-compat Vault load test |
| **Phase 2: Core Jyotish Calculations** | Shodashavarga (`D1–D60` + `D2/D3/D24/D30` variants + Vargottama/Pushkara + Birth-Time Sensitivity `±Δt` SoA sweep), Shadbala (6 strengths + Bhava + Vimsopaka + Ishta/Kashta + 4 Avasthas), Special Lagnas (`BL, HL, GL, VL, SL, IL, PP`), Upagrahas (Aprakasha + Gulika/Mandi profiles). | Phase 1 | TV1 & TV2 numeric parity (`>= 4` decimals), vector `T10` Reykjavik/Tromsø sensitivity, `<= 60 μs` Shadbala benchmark, CLI + Intent Bus parity |
| **Phase 3: Predictive Infrastructure** | Vimshottari L4–L5 (`u128` rational lazy expansion), Ashtakavarga (7-BAV, Lagna-BAV, SAV `= 337`, PAV bitmasks, Trikona/Ekadhipatya Shodhana, Shodhya Pinda, Kakshyas), Ashtakavarga transit Gochar integration, Deterministic 5-state Yoga Discovery Engine (13 families + Dasha activation). | Phase 2 | PyJHora regression + `T15` L5 sum invariants, TV1 (`ShodhyaPinda(Sun)=181`) & TV2 SAV=`337` exact, 5-state yoga classification tests |
| **Phase 4: Advanced Jyotish & Research Divisions** | Isolated `src/jaimini/` (7/8 Karakas + tie cascades, Swami/Rashi Bala, Arudhas with `raw_offset` guard, Rashi Drishti, Argala + Ketu reversal, Karakamsa/Svamsa, Chara/Narayana/Sthira/Shoola Dashas), Ashtottari (`Abhijit28` vs `27`), Dwisaptati, Shattrimshat, Kalachakra (16 tables + Gatis), Nakshatra Intelligence (Navatara, Ashtakoota, Gandanta, Vedha), Panchanga + 7-activity Muhurta Search (`swe_rise_trans` + polar handling), Varshaphala/Tajika (+ `src/arabic_parts.rs` 36 Sahams), KP (249/2193 Sub-Lords, ABCD, RP, 1–249 Prashna), `D81`, `D108` (3 variants), `D150` (`Equal150` + `UnequalShodashavarga150`). | Phase 3 | `PARABOLA-JAIMINI-REF-01` golden test, `2025-01-14` New Delhi Drik Panchanga parity, KP `15°/29°55' Ari` & Varshaphala Muntha/Saham tests, `D81/D108/D150` vector `T6, T4` |
| **Phase 5: Tropical Research Suite** | Full 5-fold Essential Dignity engine (Egyptian, Ptolemaic-Lilly, Ptolemaic-Critical Bounds; Dorothean/Ptolemaic Triplicity; Receptions; Dispositor Trees; Peregrine), Accidental Condition/Sect/Hayz/Bonification/Maltreatment, automatic lens-aware **Master of the Nativity** (Ibn Ezra Zoller/Sect/Schoener + Porphyry Oikodespotes/Kurios + Chart Ruler), first-class **Antiscia & Contra-Antiscia** (overlays, transits, synastry, bodily declination check), promoted Firdaria & Profections, Distributions through Bounds + Primary Directions, Solar/Lunar Returns (`< 0.1s`), Harmonics, Midpoint/Davison Composite, Relocation, Local Space (`+180°` North), Progressed Lunations, Uranian 90° dial. | Phase 1 (can parallelize cleanly with Phases 3–4 once Phase 1 lands) | Ibn Ezra Almuten worked fixture (`Venus=31`, checksums `101/151/121`), Antiscia `T1–T10`, stations `< 1e-7°/d`, polar sunrise & Primary Directions tests |
| **Phase 6: Unified Temporal Query Engine & Research Persistence** | `IntervalSet<E>` sweep-line algebra, Smith's-rule cost-based lazy pushdown planner, Cubic Hermite trajectory spline cache (`< 0.01"` error vs DE441), unified `TemporalQuerySpec` JSON/TOML + `powerglove-v1` extensions (`$PARABOLA_VAULT/queries/`), CSV/JSON/Markdown exports, `backup.rs` & `lan_sync.rs` integration. | Phases 4 & 5 | Vector `T8` (Saturn triple-pass + grazing), `T13` boolean laws, `T14` Saros spline accuracy (`< 0.01"`), both 5-condition Jyotish (`<= 0.5 ms`) & Tropical (`<= 0.3 ms`) benchmark budgets met |
| **Phase 7: Adaptive UI, Pinning, Search & Knowledgebase** | Extend `DashboardScreen` with equal-status Pinned Features bar, `Standard/Advanced/Research` exposure selector, Universal Feature Registry & Search (`GetFeatureCatalog`, `SearchUniversal`), Contextual Intent Bus bottom sheets (`<= 3` transitions), Jyotish (12) + Tropical (11) Observatory views inside Advanced Analysis gateway, configurable chart overlays, mobile `360×800` & desktop `1280×800` layouts, copy cleanup (`dashboard_screen.dart:2643`), and full Technique Knowledgebase entries (Antiscia, Master of Nativity, Vargas/D150, Shadbala, Ashtakavarga, Jaimini, Dashas, Panchanga, Tajika, KP, Hellenistic) + tooltip links. | Phase 6 (KB entries can track incrementally alongside Phases 2–6) | `flutter analyze --fatal-warnings`, all `360×800` & `1280×800` widget tests (0 overflow, accessibility semantics), Okabe–Ito & WCAG AA/AAA contrast checks |
| **Phase 8: Final Validation & Release Verification** | Full cross-software calculation parity (legacy engine / JHora / Maitreya / Drik), 15+ benchmark suite regression verification, memory/CPU profiling (verify lazy L5 & 30-kyr wave streaming), zero-new-dependency & `Apache-2.0` license audit, `src/ffi.rs == 14` invariant, `./scripts/verify_release_readiness.sh`, F-Droid / signed APK / Flatpak / Snap / Desktop / CLI multi-platform validation. | Phase 7 | 100% Rust & Flutter tests pass, 0 analyzer/compiler warnings, benchmark budgets met, `verify_release_readiness.sh` 0 fail / 0 warn |

---

## Post-Phase-8: Corpus-driven additions (2026-12-06)

The convention audit (`CORPUS_CONVENTIONS_AUDIT.md`) surfaced techniques the corpus
uses that were outside the original phase tables. These are now landed, each with
an intent-bus entry, a CLI command and a feature-registry entry:

| Addition | Module | Corpus support | Verification |
| :--- | :--- | :--- | :--- |
| Classical moiety orbs (`moiety_classical`) | `chart_calc.rs` / `chart_settings.rs` | Ptolemy, Lilly | per-planet radii + end-to-end Jupiter–Saturn trine test (9° in, 10° out) |
| Unequal planetary hours, local-day resolution | `tropical/planetary_hours.rs` | 87 notes | day/night thirds, polar guard, afternoon-chart test |
| Electional search + custom-election alerts | `tropical/electional.rs`, `election_store.rs` | electional recurring in 36 Faces | six weighted components, VOC veto, alert store |
| Classical horary judgment | `tropical/horary.rs` | translation 23, prohibition 19, besiegement 9, refranation 6 notes | translation, collection, refranation (applying body), prohibition, besiegement, five-dignity reception |
| Decumbiture crisis days + 8th/12th lords | `tropical/decumbiture.rs` | 38 decumbiture, 138 medical notes | crisis days 7/14/21/28, 6th/Asc/8th/12th significators |
| Mundane ingresses & grand conjunctions | `tropical/mundane.rs` | grand conjunction / ingress notes | Aries ingress, Jupiter–Saturn series, trigon shift |
| Gandanta junctions | `vedic/gandanta.rs` | 43 notes | three knots, Ganda Moola, Abhukta Mula, configurable orb |
| Sudarshana Chakra | `vedic/sudarshana.rs` | 16 notes / 3 slugs | Lagna/Chandra/Surya frames, strong/mixed/weak |
| Sunapha/Anapha/Durudhara, Adhi, Amala, Kamala | `vedic/yogas.rs` | 74 / 41 / 2, 20 / 11 / 3 notes | 5-state qualified yogas |
| Complete Lajjitadi avasthas | `vedic/shadbala.rs` | BPHS | Trushita, Kshobhita, Saturn/benefic company |

Still open by design: Shayanadi avasthas (ambiguous in the extracted BPHS text) and
Sarvatobhadra (a separate 9×9 transit/vedha grid). The 7,472 figure/page items in
`review/QUEUE.md` are now fully resolved (0 open) by the vision pass; 36,349 figure
notes were extracted and 36,356 notes are tagged `#needs-check` for verification.
