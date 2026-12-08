# PARABOLA Advanced Sidereal Engine (`laminar_one::sidereal`)

**Component:** `laminar_one::sidereal` (`core/LaminarOne/src/sidereal/`)  
**License:** `Apache-2.0`  
**Astronomical Kernel:** Laminar One with the legacy-compatible `2.10.03` API + embedded JPL `DE441`  

---

## 1. Architectural Overview

PARABOLA exposes precession, nutation, frame bias, reference planes, projection geometry, stellar anchors, and ayanamsha zero-point definitions as independently configurable computational stages rather than monolithic flags. Every public layer in PARABOLA delegates to the same engine:

1. **Core (`laminar_one::sidereal`)**: Pure-Rust 3×3 orthogonal frame matrices (`RotationMatrix3`), two-part `JulianDate` (`day + fraction`), internal radian geometry (`f64`), thread-safe legacy state isolation (`ScopedStateGuard`), ICRS stellar propagation, invariable-plane calculations, diagnostics, and Rayon parallel batch transforms.
2. **Engine Analysis & Ledger (`parabola` crate / Aphelion Intent Bus)**: Propagates `Option<SiderealConfig>` through planetary positions, Houses (Whole Sign & quadrant cusps), Lots, Nakshatra/Pada/Lord attribution, Zodiacal Releasing, Lunation contexts, Sparse uncertain charts, Year Ephemeris breakdowns, Case Vault TOML serialization, portable QR/bundle shares, and Cast stage broadcasts. When `sidereal_config` is `None`, existing tropical and legacy sidereal charts remain bit-for-bit unchanged.
3. **Rust CLI (`parabola` & `parabola_cli`)**: `parabola sidereal {list, inspect, compare, models, diagnostics, benchmark}` and `parabola laminar sidereal ...` dispatch directly through the Intent Bus.
4. **Flutter GUI (`flutter_ui`)**: Exposes a collapsible **`Advanced Sidereal Options`** dropdown inside Chart Settings and New Case creation plus the 4-tab **`Sidereal Observatory`** screen (`Compare`, `Drift`, `Diagnostics`, `Benchmarks`).

### 1.1 Six-Stage Separation of Concerns

The engine enforces strict boundaries between:

1. **Planetary Ephemeris Calculation**: JPL `DE441` (via legacy ephemeris) produces barycentric/geocentric states.
2. **Celestial Reference-Frame Transformation**: `RotationMatrix3` maps between ICRS/GCRS, Mean Equator J2000.0, B1950.0, Ecliptic of Date, Fixed Reference Epochs (`t0`), Fixed & Experimental Invariable Planes, IAU Galactic coordinates, and custom Euler Z-X-Z frames.
3. **Precession & Nutation**: Decoupled `PrecessionModel` and `NutationModel` evaluated at TT with explicit compatibility validation.
4. **Sidereal Zero-Point Determination**: `Ayanamsha` (standard named modes, `0..=46` IDs, custom `(t0, offset)` definitions, or 3D propagated `StellarAnchor` points).
5. **Ecliptic Projection**: Explicit `ProjectionMethod` selection (`TraditionalAyanamshaSubtraction`, `EclipticOfDateConsistent`, `ReferenceEpochProjection`, `FixedStarBound`, `SolarSystemPlaneProjection`).
6. **Astrological Interpretation**: Sign/degree/Nakshatra/Pada/Lord/house/aspect/lot computation in `parabola::analysis`.

---

## 2. Audit of the legacy engine (`2.10.03` behaviour)

Before implementing custom components, Laminar One audited the legacy engine's documented behaviour and public API:

- **Covered Capabilities**:
  - JPL `DE441` ephemeris reader and `swe_calc_ut` planetary/lunar positions and barycentric 6-states.
  - Vondrák, Capitaine & Wallace (2011) long-term precession (`SEMOD_PREC_VONDRAK_2011` via `swi_precess` / `swi_ldp_peps`).
  - Nutation evaluators (`swi_nutation` for `IAU 2000A`, `IAU 2000B`, `IAU 1980`) and sidereal ayanamsha table (`swe_get_ayanamsa_ex_ut`).
  - Built-in sidereal plane bits (`SE_SIDBIT_ECL_T0`, `SE_SIDBIT_ECL_DATE`, `SE_SIDBIT_SSY_PLANE`, `SE_SIDBIT_USER_UT`).
- **Thread-Safety Finding**:
  - `swe_set_astro_models` and `swe_set_sid_mode` mutate thread-local `swed` state.
  - `ScopedStateGuard` guarantees deterministic teardown (`swe_set_astro_models(null)` / `swe_set_sid_mode(SE_SIDM_FAGAN_BRADLEY, 0, 0)` on `Drop`), preventing model or ayanamsha leakage across Rayon worker threads.
- **Native Rust Implementations in `laminar_one::sidereal`**:
  - Pure-Rust 3×3 orthogonal transformation pipeline (`IAU 2006 P03` Fukushima-Williams & equatorial triad, `IAU 2000`, `Legacy IAU 1976`, `Laskar 1986` 10th-order secular obliquity/precession, custom user polynomials, and Capitaine et al. 2005 P03 nutation adjustment undo when pairing `IAU 2000` precession with `IAU 2000A`).
  - ICRS 6-parameter 3D space-motion stellar propagation (`StellarAnchor`).
  - Souami & Souchay (2012) Fixed Invariable Plane (`Ω = 107.582569°`, `i = 1.578701°`) and experimental instantaneous DE441 barycentric `L = Σ GM_i (r_i × v_i)` plane.
  - IAU 1958 / Hipparcos Galactic frame triad (`α_G = 192.85948°`, `δ_G = +27.12825°`, `l_NCP = 122.93192°`) and user-defined Euler Z-X-Z `CustomReferenceFrame`.
  - 32-slot thread-local cache (`PreparedSiderealTransform`) keyed by FNV-1a over `(JD day, JD fraction, SiderealConfig)` so batch transformations reuse precomputed 3×3 matrices.

---

## 3. Astronomical Models & Compatibility Rules

### 3.1 Precession Models (`PrecessionModel`)

| Variant | Primary Reference | Documented Epoch Span | Default Frame Bias | Notes |
| --- | --- | --- | --- | --- |
| `Vondrak2011` | Vondrák, Capitaine & Wallace, *A&A* 534, A22 (2011) | `-198,000 .. +202,000` CE | `Iau2006` | Long-term model matching IAU 2006 near J2000; evaluated by the native Rust matrix pipeline |
| `Iau2006` | Capitaine, Wallace & Chapront, *A&A* 412, 567 (2003); IAU 2006 Res. B1 | `-1,000 .. +3,000` CE | `Iau2006` | Modern contemporary standard (P03); pair with `Iau2000A` for sub-mas consistency |
| `Iau2000` | Mathews, Herring & Buffett (2002) | `1,000 .. 3,000` CE | `Iau2000` | Transitional precession distinct from `IAU 2000A` nutation |
| `LegacyIau1976` | Lieske et al., *A&A* 58, 1–16 (1977) | `1,800 .. 2,200` CE | `None` | FK5-era historical model for reproduction & comparison |
| `Laskar1986` | Laskar, *A&A* 157, 59–70 (1986); Bretagnon & Francou (1988) | `-8,000 .. +12,000` CE | `Iau2006` | 10th-degree secular polynomial over ±10 kyr around J2000 |
| `Custom` | User-supplied Horner polynomials `(zeta_A, z_A, theta_A, eps_A)` | Explicit `valid_from_year .. valid_until_year` | `Iau2006` | Must declare explicit bounds |

> **Owen (1990):** available in the core frame pipeline as `SEMOD_PREC_OWEN_1990` (10), from Owen's published Table 4-2 and validated against JPL Horizons (≤ 0.12″, 4500 BC–AD 9000); the default precession blends into it outside the years 0–4000 as Swiss Ephemeris 3.00 documents. It is not yet a `PrecessionModel` variant of this sidereal engine.

### 3.2 Nutation Models (`NutationModel`) & Strict Compatibility

- `Iau2000A`: Full 1,365-term MHB2000 series (~0.2 mas). Applies Capitaine et al. (2005) P03 secular adjustments automatically when paired with `Iau2006` or `Vondrak2011`; removes those P03 adjustments when paired with `Iau2000`.
- `Iau2000B`: Fast 77-term lunisolar series (~1 mas, legacy ephemeris default).
- `Iau1980`: Wahr (1981) / Seidelmann (1982) 106-term FK5 series (~15 mas).
- `None`: Zero nutation (`Δψ = 0`, `Δε = 0`) for mean-of-date or fixed-epoch frames.

**Zero Silent Fallbacks:** `SiderealConfig::validate(...)` rejects mathematically invalid combinations with `SiderealError::IncompatibleModels` or `SiderealError::UnsupportedEpoch` (unless `allow_extrapolated_epochs: true` is explicitly set, which emits a diagnostic warning):

- `LegacyIau1976` + `Iau2000A` -> **Rejected**.
- `Iau1980` with any precession other than `LegacyIau1976` -> **Rejected**.
- Epochs outside `[valid_from_year, valid_until_year]` -> **Rejected** unless `allow_extrapolated_epochs == true`.
- Non-monotonic or inverted reference frames / NaN or infinite coordinates -> **Rejected** with `SiderealError::InvalidConfiguration` / `InvalidCoordinates`.

### 3.3 Reference Frames, Projections & Time Scales

- **`ReferenceFrame`**: `EclipticOfDate`, `MeanEclipticOfDate`, `J2000`, `B1950`, `FixedEpoch(JulianDate)`, `SolarSystemInvariable`, `ExperimentalInstantaneousInvariable`, `Galactic`, `Custom(CustomReferenceFrame)`.
- **`ProjectionMethod`**:
  1. `TraditionalAyanamshaSubtraction`: Tropical longitude of date minus ayanamsha.
  2. `EclipticOfDateConsistent`: 3D ecliptic-of-date reference transformation.
  3. `ReferenceEpochProjection`: Fixed-epoch (`t0`, `J2000`, `B1950`) precession-corrected ecliptic rotation.
  4. `FixedStarBound`: Star-locked ecliptic anchored to 3D space-propagated `StellarAnchor` (`Spica`, `RevatiZetaPsc`, `PushyaDeltaCnc`, `MulaLambdaSco`, `Aldebaran`, `Regulus`, `Antares`, `GalacticCenterSgrA`, `GalacticPoleIau1958`, `GalacticPoleModern`, or `Custom`).
  5. `SolarSystemPlaneProjection`: Fixed Souami & Souchay (2012) invariable plane (`SE_SIDBIT_SSY_PLANE` parity) or explicitly opt-in `ExperimentalInstantaneousInvariable`.
- **`TimeScale`**: Supports both `Ut` (Universal Time, converted to TT via `swe_deltat_ex`) and direct `Tt` (Terrestrial Time).

---

## 4. Reproducibility Fingerprinting & Diagnostics

Every sidereal chart calculation and `GetSiderealDiagnostics` call emits a canonical 128-bit FNV-1a / SplitMix fingerprint formatted as:

```text
L1SID-v1-<32 lowercase hex characters>
```

Inputs digested into the canonical byte stream include:
- Schema tag (`L1SID-v1`)
- kernel version (`swe_version`) and ephemeris identifier (`DE441`)
- Exact IEEE-754 bit representation of two-part `JulianDate` (`day`, `fraction`)
- Effective calculation flags (`i32`)
- Canonicalized `SiderealConfig` fields (`PrecessionModel`, `NutationModel`, `FrameBiasModel`, `Ayanamsha`, `ReferenceFrame`, `ProjectionMethod`, `TimeScale`, `ExecutionBackend`, extrapolation flag).

`SiderealDiagnosticReport` also records matrix orthogonality error `||R^T R - I||_∞`, matrix determinant `det(R)`, computed ayanamsha (degrees and radians), supported epoch span, invariable-plane pole orientation (when applicable), and any active extrapolation warnings.

---

## 5. Aphelion Intent Bus, Rust CLI & Flutter UI

### 5.1 Intent Bus Commands (`src/intent.rs`)

- **Chart / Analysis Propagation**: `GetChartAnalysis`, `GetZrPeriods`, `GetLunationContext`, `GetSparseChart`, and `GetYearEphemeris` all accept optional `sidereal_config: Option<SiderealConfig>`. Chart analyses return `reproducibility_fingerprint`, `sidereal_diagnostics`, and per-body Vedic Nakshatra / Pada / Vimshottari Lord fields.
- **Sidereal Research & Preset Intents**:
  - `GetSiderealCatalog { ayanamsha }`
  - `InspectSiderealAyanamsha { key, jd_ut, config }`
  - `CompareSiderealConfigs { jd_ut, configs, specs, body_ids, sweep_start_year, sweep_end_year, sweep_steps }`
  - `GetSiderealDiagnostics { jd_ut, config }`
  - `RunSiderealBenchmark`
  - `ListSiderealPresets`, `SaveSiderealPreset { preset }`, `DeleteSiderealPreset { id }` (persisted in `$PARABOLA_VAULT/sidereal_presets.json`).

### 5.2 Rust CLI (`parabola` / `parabola_cli`)

Both `parabola` and `parabola_cli` accept identical sidereal subcommands (with `--json` supported on every command, plus the `parabola laminar sidereal ...` alias):

```bash
parabola sidereal list
parabola sidereal inspect lahiri --year 2026.5
parabola sidereal inspect spica --precession iau2006 --nutation iau2000a
parabola sidereal compare --configs lahiri,fagan,true_citra,invariable --sweep -1000:2500:15
parabola sidereal models
parabola sidereal diagnostics --spec invariable --year 2026.5
parabola sidereal benchmark
```

### 5.3 Flutter GUI (`flutter_ui`)

- **`AdvancedSiderealOptionsDropdown`** (`flutter_ui/lib/widgets/advanced_sidereal_options_dropdown.dart`):
  - Collapsed by default behind `"Advanced Sidereal Options"` inside `_ChartSettingsSheet` (`ChartViewScreen`) and `CreateCaseScreen`.
  - Exposes 8 built-in presets, user-saved custom presets, Precession / Nutation / Reference Frame / Projection selectors with automatic compatibility enforcement notices, Custom Reference Epoch & Fixed-Star Anchor builders, UT/TT toggle, Extrapolation toggle, and direct Observatory launch.
  - Active chart configurations forward across navigation to Zodiacal Releasing (`ZRViewScreen`), Lunations (`LunationsViewScreen`), and Year Ephemeris (`YearEphemerisScreen`).
- **`SiderealObservatoryScreen`** (`flutter_ui/lib/screens/sidereal_observatory_screen.dart`):
  - Route `/sidereal_observatory` featuring 4 tabs: **`Compare`** (multi-config longitude & spread matrix), **`Drift`** (epoch-sweep ayanamsha divergence curves via `CustomPainter`), **`Diagnostics`** (live provenance, `||R^T R - I||`, fingerprint badge), and **`Benchmarks`** (7-workload native benchmark runner).

---

## 6. Measured Release Benchmarks

Measured with `cargo build --release` followed by `./target/release/parabola sidereal benchmark`:

| Workload | Iterations | Total (ms) | Latency / Op | Throughput (ops/sec) |
| --- | ---: | ---: | ---: | ---: |
| 1. Single-position transform (warm) | 10,000 | 2.355 ms | 235.5 ns | 4,245,695 |
| 2. 10-position chart transform (cached) | 1,000 | 0.352 ms | 352.4 ns | 2,837,958 |
| 3. 1,000-position 3D frame batch | 50 | 5.890 ms | 117,791.0 ns | 8,490 |
| 4. 1,000,000-position parallel 3D batch (Rayon) | 1,000,000 | 12.658 ms | 12.7 ns | 78,999,063 |
| 5. Multi-epoch DE441 chart (10 epochs x 10 bodies) | 10 | 2.692 ms | 269,192.1 ns | 3,715 |
| 6. Ayanamsha sweep (6,000 daily epochs) | 6,000 | 627.465 ms | 104,577.5 ns | 9,562 |
| 7. Multi-config 5x5 matrix comparison | 25 | 0.111 ms | 4,459.1 ns | 224,262 |

---

## 7. Clean-Room & License Provenance

- Mathematical formulations for IAU 2006/2000A, Lieske IAU 1976, Laskar 1986, Hipparcos/Murray 1989 Galactic triad, and Souami & Souchay 2012 Invariable Plane are implemented cleanly in Rust directly from published peer-reviewed astronomical literature. No external IAU SOFA C source code was copied into Laminar One.
- Published under `Apache-2.0`.

---

## 8. Phase 0 Architecture Cross-References

Stages 1–5 of `laminar_one::sidereal` documented above serve as the single canonical sidereal transformation foundation for PARABOLA's Stage-6 Jyotish Observatory and Tropical Research expansions. Do not duplicate coordinate transforms outside `PreparedSiderealTransform`. For downstream specifications, see:

- [CALCULATION_CONVENTIONS.md](CALCULATION_CONVENTIONS.md) — Cross-software ayanamsa presets (`Lahiri`, `TrueChitrapaksha`, `KrishnamurtiVp291`, `TruePushya`, `Raman`, `Yukteshwar`, `FaganBradley`), node rules, Bhava Madhya vs Western cusps, and `parabola-profile-v1` provenance.
- [JYOTISH_ARCHITECTURE.md](JYOTISH_ARCHITECTURE.md) — Stage-6 Jyotish Observatory, `FullChartAnalysis` node/house fixes, Varshaphala/Tajika, KP 249/2193, and Prashna profiles.
- [DIVISIONAL_CHARTS.md](DIVISIONAL_CHARTS.md) — Shodashavarga (`D1`–`D60`), `D81`, `D108`, and Equal/Unequal `D150` Nadiamsa built over `LaminarOne` sidereal longitudes.
- [ASTRONOMICAL_VALIDATION.md](ASTRONOMICAL_VALIDATION.md) — `CircleTicks` integer-scaled boundary invariance, DE441 precision, `swe_rise_trans` polar fallbacks, and cross-software parity gates.
