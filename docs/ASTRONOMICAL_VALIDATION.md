# PARABOLA — Astronomical Validation, Numerical Stability & Birth-Time Sensitivity (Phase 0)

**Authority:** Agent F (Astronomy & Orbital Mechanics), Agent G (Applied Mathematics & Computational Geometry), Agent E (Sidereal Parity)  
**Primary Core Reuse:** `core/LaminarOne` (original Rust engine with a legacy-compatible `swe_*` API, embedded clean-room ephemeris blob covering DE441 `-13000..+17000 CE` plus AST300 asteroids and fixed-star/ΔT tables, `PreparedSiderealTransform`, `ScopedStateGuard`, `swe_rise_trans`, `swe_houses_ex2`, `swe_pheno_ut`, `swe_nod_aps_ut`, `swe_azalt`, `swe_sol_eclipse_when_glob`, `swe_lun_eclipse_when`).

> **Status note (2026-12-14):** the black-box parity target is now the Swiss Ephemeris 3.01.00 release line (`aloistr/swisseph3` tag `v3.01.00`); see `parity_bench/findings/2026-12-14-swisseph-3.01.md` and `2026-12-08-swisseph-3.00.md` for the SE3 behaviour, fictitious-body/`seorbel`, and state/API updates. References below to `2.10.03`/`2.10.04` are retained as historical validation context for the original legacy-compatible API and ΔT validation work.

---

## 1. Existing Numerical & Astronomical Bugs Identified in Phase 0

| Location | Defect Found | Required Phase 1 Fix |
| :--- | :--- | :--- |
| `src/lots.rs:198`, `src/zodiac.rs:107` | `if r < 0.0 { r + 360.0 }` allows `-1e-17 + 360.0 == 360.0`, producing sign index `12`; preserves `-0.0` | Route all normalization through strict `mod_360(deg)` in `laminar_one::geom` |
| `src/zodiac.rs:119-136` | `sec_rem.round()` carries `29°59'59.6"` into `0°00'00"` of next sign while `(lon / 30.0).floor()` stays in previous sign | Classify sign/DMS uniformly from exact `CircleTicks` (floor seconds or carry consistently across engine & UI) |
| `LaminarOne/src/sidereal/models.rs:485` | `span = 360.0 / 27.0; (deg / span).floor()` fails at exact rationals like `280.0 / 3.0` (`6.999999999999999` → Punarvasu `6` instead of Pushya `7`) | Replace with exact `CircleTicks::partition_exact(TICKS_PER_NAKSHATRA)` (`k ∈ {1,7,11,14,22,25}` now exact) |
| `src/patterns.rs:873`, `lunations.rs:306`, `engine.rs:367` | Redundant golden-section (26 evals on non-smooth `|sep - α|`), wrap bug in `crosses()`, ~1,540-eval ingress scan skipping Moon | Replace with unified `brent_root_offset` + adaptive Lipschitz-guarded bracketing |
| `src/lunations.rs:234, 424` | `is_out_of_bounds` reads tuple slot 5 (hardcoded `0.0`) instead of `dec`, and hardcodes `23.439°` instead of true obliquity | Fix tuple index and use `crate::analysis::true_obliquity_deg(jd)` |
| `src/analysis.rs:1121` | `SOUTH_NODE_ID` fallback omits `SEFLG_SIDEREAL` when `sidereal_config.is_some()` | Route through `calculate_planets_sidereal` and enforce `λ_Ketu = mod_360(λ_Rahu + 180.0)` |
| `src/ops.rs:565` | `jd_to_utc` rounding `59.999s` hits `hour = 24` rollover | Adopt pre-rounded `jd + 0.5 / 86400.0` idiom from `src/patterns.rs:62` |
| `LaminarOne/src/sidereal/batch.rs:65` | `cache_key()` heap-allocates `Vec::with_capacity(128)` per TLS lookup | Use stack-only streaming FNV-1a 64-bit key |

---

## 2. DE441 Precision, Time Scales & Coordinate Modes

- **Precession / Nutation / $\Delta T$ Defaults (`LaminarOne/src/bindings.rs:712,720,746`):** `SEMOD_PREC_VONDRAK_2011` (stable ±200,000 yr), `SEMOD_NUT_IAU_2000B` (`< 1 mas` 1995–2050; optional `IAU_2000A`), `SEMOD_DELTAT_STEPHENSON_ETC_2016` (`SE_TIDAL_DE441 = -25.936 "/cy²`).
- **Four Coordinate Modes vs. JPL Horizons:**
  1. **Apparent Geocentric of Date** (`SEFLG_SWIEPH | SEFLG_SPEED`, default): `< 0.001"` (1500–2500 CE), `< 0.05"` deep time.
  2. **Astrometric (`SEFLG_ASTROMETRIC`)**: removes annual aberration (`~20.5"`) & solar deflection (`≤ 1.75"`), `< 0.001"`.
  3. **True Geometric (`SEFLG_TRUEPOS`)**: instantaneous geometric vector (`~4'–5'` outer-planet diff), `< 0.001"`.
  4. **Topocentric (`SEFLG_TOPOCTR` + `swe_set_topo`)**: Moon parallax up to `61.5'` (`1.025°`), `< 0.01"` via `ScopedStateGuard`.
- **Deep-Time $\Delta T$ Advisory:** Expose `delta_t_sec` (`swe_deltat_ex`) and `jd_tt`. When `|year - 2000| > 400`, surface an informational uncertainty note indicating Earth rotation uncertainty shifts ASC/MC (~`0.25°/min` of $\Delta T$ uncertainty) without affecting geocentric planetary longitudes.

---

## 3. Horizon Events (`swe_rise_trans`) & Polar Graceful Degradation

Wrap `swe_rise_trans` in a non-panicking enum `RiseTransOutcome`:
```rust
pub enum RiseTransOutcome {
    Event { jd_ut: f64 },
    CircumpolarAlwaysAbove { min_alt_deg: f64 },
    CircumpolarAlwaysBelow { max_alt_deg: f64 },
    Unavailable(String),
}
```
When `swe_rise_trans` returns `-2` (`|φ| ≳ 65.7°` Sun or `≳ 61°` OOB Moon), query instantaneous altitude via `swe_azalt(jd_ut, SE_EQU2HOR, ...)` (`xaz[2]` apparent, `xaz[1]` true) to classify `CircumpolarAlwaysAbove` vs `CircumpolarAlwaysBelow`.
- **Polar House Fallback (`|φ| > 90° - ε ≈ 66.56°`):** When Placidus (`'P'`) or Koch (`'K'`) fails in `swe_houses_ex2`, accept Porphyry fallback cusps (`house_system_fallback: Some("Porphyry (polar latitude)")`) instead of aborting, and surface `asc_is_retrograde: ascmc_speed[0] < 0.0`.
- **Whole-sign fallback at extreme latitude:** Outside populated latitudes (`|φ| ≳ 66.5°`, and in particular at exactly `±90°` where Alcabitius' semi-arc and Krusinski's zenith/meridian construction are singular — see `PROVENANCE.md`), the CLI and UI may fall back to **whole-sign houses** (`house_system_fallback: Some("Whole sign (extreme latitude)")`) rather than present a cusp set derived from a pole where no stable value exists. The core evaluates the mathematical limit at `90° − 1e-6°` and returns those regularized quadrant-house values for API/script callers; the fallback is a presentation-layer policy, not a core failure.
- **Planetary Day / Hour Fallback:** Use `SE_CALC_MTRANSIT` (solar noon $t_{\text{noon}}$) & `SE_CALC_ITRANSIT` (solar midnight) to synthesize equal 12-hour day/night spans (`polar_hour_fallback: Some("meridian_equal_12h")`) and avoid `NaN`.

---

## 4. Exact Integer-Scaled Circle Lattice (`laminar_one::geom`)

Define one canonical 40-bit integer circle modulus divisible by **every** classical astrological partition and milli-arcsecond unit:
$$\text{CIRCLE\_TICKS} = 2^{10} \cdot 3^{6} \cdot 5^{6} \cdot 7 \cdot 11 = \mathbf{898{,}128{,}000{,}000} \quad (\approx 1.443\;\mu\text{as/tick})$$

- **Exact Integer Cell Widths:** Signs (`÷12`): `74_844_000_000`; Nakshatras (`÷27`): `33_264_000_000`; Padas/D9 (`÷108`): `8_316_000_000`; D2–D60, D81 (`924_000_000`), D108 (`693_000_000`), D144 (`519_750_000`), D150 (`498_960_000`), Kakshya (`÷8` of sign = `9_355_500_000`), KP Sub-Lords (`÷3240` base: `277_200_000`, Sub-Sub `2_310_000`), Tithi (`29_937_600_000`), Karana (`14_968_800_000`), Yoga (`33_264_000_000`), Antiscia axis (`449_064_000_000`).
- **Cross-Platform x86_64 vs. ARM64 FMA Invariance Proof:** DE441 Chebyshev + `sidereal` 3×3 rotation + ayanamsa subtraction accumulates $\le 4.0 \times 10^{-12}\ ^\circ = 0.010\;\text{ticks} \ll 0.5\;\text{ticks}$ (`50×` safety margin). Rounding via `round_ties_even` onto `CircleTicks` yields bit-identical discrete indices across x86_64, ARM64, and RISC-V, while retaining `1 tick = 1.443 μas` (`693×` finer than DE441 precision).
- **Unified Primitive (`AngleDeg`):** Pairs `deg: f64` in `[0.0, 360.0)` with `ticks: CircleTicks` and exposes `BoundaryProximity { dist_lower_arcsec, dist_upper_arcsec, distance_to_boundary_arcsec, nearest_side }` directly for Birth-Time Sensitivity.

---

## 5. Unified Root-Finding Tolerances (`brent_root_offset`)

All continuous event roots solve `g(t_ref + u) == 0` using relative offset `u` around `JulianDate` (preserving sub-millisecond resolution across the 30,390-year DE441 span) with branch-cut guard `|g(a)| < 90° && |g(b)| < 90° && g(a)*g(b) <= 0`:
- **Solar Return:** Seed `t_birth + ΔY · P_yr`, 1 Newton step + Brent -> **`< 1e-6°` (`< 0.1 s`, target `< 1e-8°` in `3–5` calls)**.
- **Lunar Return:** Seed `t_birth + n · 27.321582`, bracket `±2.5 d` -> **`< 1e-5°` (`< 0.1 s`, `4–5` calls)**.
- **Stations ($\dot{\lambda} = 0$):** Exact `SEFLG_SPEED` velocity (`1d/2d/5d/15d` steps) + Brent -> **`|v| < 1e-7°/d`, `|Δt| < 1e-5 d` (`5–7` calls)**.
- **Eclipses:** Native `swe_sol_eclipse_when_glob` / `swe_sol_eclipse_when_loc` / `swe_lun_eclipse_when` (`< 1.0 s` on central/umbral contacts).
- **Panchanga Boundaries:** Newton estimate from instantaneous speed + `±1.5 h` bracket + Brent (`3–4` calls/limb, `< 10 ms`).

---

## 6. Birth-Time Sensitivity Engine (`±Δt` Uncertainty Propagation)

Ascendant speed $\dot{\lambda}_{\text{Asc}}$ varies strongly with latitude (`0.14–0.55°/min` at `51.5°N`, spiking `> 2.5°/min` at `64.15°N` Reykjavik = `12s/D60, 5s/D150`, and reversing sign above `66.56°`). Rather than brute-forcing every second:
1. Build a `K`-anchor `swe_houses_ex2` grid across `[t0 - Δt, t0 + Δt]` (`~10 min` spacing, `2 min` above `63°`, detecting retrograde ASC flips cleanly). Special Lagnas (`HL/GL/BL/PP`) solve closed-form linear equations in `O(1)`; Arudhas change only when D1 flips.
2. **Stage A (Zero-Cost Prune):** Any factor whose `BoundaryProximity > V_max * Δt` returns immediately with `stable = true, stability_score = 1.0, total_flips_in_window = 0`.
3. **Stage B (Brent Flip Extraction):** Solve exact boundary flip timestamps `[t_prev, t_next]`, uniform score $S_{\text{unif}} = (t_{\text{hi}} - t_{\text{lo}}) / (2\Delta t)$, Gaussian posterior confidence ($\sigma = \Delta t / 2$), `nearest_flip_margin_sec`, and alternative outcome list.

---

## 7. Cross-Software Parity Gates & Mandatory Test Vectors (`T1–T15`)

- **Software Parity Targets (vs. legacy engine `2.10.03`, JHora, Maitreya):** Ayanamsa `< 0.01"`; planetary longitude `< 0.5"` (same DE441/nutation) or `< 1.0"` (cross-nutation); cusps `< 1.0"`; Solar Return `< 1.0 s`; 100% discrete label match whenever `>= 1"` from boundary.
- **Mandatory Edge-Case Vector Suite (`T1–T15`):**
  - `T1`: `mod_360` (`{-0.0, -1e-17, 360.0, 359.99999999999994}`) → `+0.0`, `sign = 0`.
  - `T2`: `29.999999999999996°` (`sign=1`) vs `29.9999°` (`sign=0, DMS=29°59'59"`).
  - `T3`: `k·40/3` (`280.0/3.0°` Pushya boundary exact match).
  - `T4`: `D150` non-binary decimals (`0.6° / 0.2° -> 3` exact).
  - `T5`: Parashara unequal `D30` boundaries (`5, 10, 18, 25°` odd; `5, 12, 20, 25°` even).
  - `T6`: `D108` non-commutativity (`D9∘D12 != D12∘D9` at `4° Ari`) + `D81 == D9∘D9`.
  - `T7`: Antiscia & Contra-Antiscia seam wraps & involutions.
  - `T8`: Retrograde Saturn triple pass + Mercury grazing non-crossing minimum.
  - `T9`: Solar Return across `0°/360°` equinox seam (`<= 5` calls, `< 1e-8°`).
  - `T10`: Reykjavik (`64.15°N`) D60/D150 cadence & Tromsø (`69.65°N`) polar ASC reversal.
  - `T11`: Deep-time precision at `JD = -3_000_000` & `+7_900_000` (`< 10 ms`).
  - `T12`: Chara Karaka near-tie degree swap detection (`< 0.1 s`).
  - `T13`: `IntervalSet` boolean algebra identities (`∩, ∪, \, ^c`).
  - `T14`: Cubic Hermite spline `max |err| < 0.01"` across 18.6-yr Saros (100k test epochs vs DE441).
  - `T15`: Exact `u128` rational Vimshottari L1–L5 & `1/9 ns` ZR L1–L8 sum invariants.

---

## 8. Independent JPL Horizons Regression Gate

The legacy parity harness compares PARABOLA against the legacy engine, so a
shared mistake would pass both. `tests/horizons_reference_test.rs` closes that
loop against **NASA/JPL Horizons** itself, using the committed corpus
`parity_bench/horizons_truth.tsv` (fetched live by
`parity_bench/fetch_horizons_truth.py`): 15 bodies × 12 epochs from 1850 to
2050, in both TT and UT, with apparent geocentric RA/Dec, ICRF RA/Dec,
distance, range-rate and observer ecliptic lon/lat.

Measured on the CI profile blob (2026-11):

| Half | Vectors | Worst Δlon | Worst Δlat | Worst ΔRA/ΔDec | Worst Δdist |
| :-- | --: | --: | --: | --: | --: |
| TT (`swe_calc`) | 180/180 | **0.43″** (Juno, 1850) | **0.07″** | **0.41″/0.20″** (Mars) | **3.4 × 10⁻¹¹ AU** |
| UT (`swe_calc_ut`) | 180/180 | **3.04″** (Moon, 2050) | **0.22″** | **2.94″/0.95″** (Moon) | — |

The UT half is dominated by the Moon and is the ΔT extrapolation at 2050, not
an ephemeris error; the TT half (same data, no ΔT) is sub-arcsecond. Bounds are
pinned at 1″/0.5″/1 × 10⁻⁹ AU (TT) and 10″/5″ (UT) so a real regression fails
while the future-ΔT tail does not. Distances are compared for Sun–Mars only:
Horizons commands for Jupiter–Pluto are their barycentres while `swe_calc`
returns the planet centre (a few thousand km of moon-system offset).

The test **skips** when no ephemeris blob is mounted, so a source-only checkout
stays green; CI packs the full DE441 blob first and then runs
`scripts/run_legacy_parity_suite.sh`, which includes it.

### 8.1 Heliocentric light-time gate

`tests/lighttime_horizons_test.rs` closes the second half of the same loop
for the light-time reduction. Horizons VECTORS with `CENTER=500@10` (Sun
body centre) and `VEC_CORR=LT` returns the target at emission time in the
ICRF/J2000 equatorial heliocentric frame; Swiss `SEFLG_HELCTR` without
`SEFLG_TRUEPOS` applies the same reduction. Comparing our core directly to
the recorded vectors isolates the light-time code from the geocentric frame
stack:

| Body | Epoch (TDB) | Angular Δ | Position Δ |
| :-- | :-- | --: | --: |
| Mercury | 2016-01-01 | **0.023″** | **3.6 × 10⁻⁸ AU** |
| Mars | 2016-01-01 | **0.021″** | **1.7 × 10⁻⁷ AU** |

Bounds are 0.1″ and 1 × 10⁻⁵ AU. The vectors are independent of both our
engine and the legacy engine, so a shared light-time mistake cannot pass.

---

## 9. FFI Error Contract

Every `swe_*` entry point is compiled `extern "C"`; a Rust panic there cannot
unwind and calls `abort()`, killing the Flutter/CLI host with no catchable
error. The contract is therefore **no panic across the ABI**:

* Fallible internals return `Result<_, String>`; the C entry points translate
  `Err` into `rc = -1` plus a message in `serr`.
* Null output pointers are rejected before any dereference.
* The deepest realistic failure is a request for the osculating lunar point
  (`True Node`, `Osculating Apogee`, interpolated apsides) at a date with no
  usable numerical Moon kernel. That path previously `unwrap()`ed the kernel;
  it now surfaces
  `"JD <t> outside analytical MOSEPH limits [-3000..+3000]"` (or the DE441
  span message) as a normal error.
* `swe_nod_aps_ut` evaluates every non-mean body from its osculating ICRS
  state. The mass term in its two-body GM is built from a Sun..Earth element
  table, so an unconditional lookup panicked for ids above 14 (Chiron,
  Pholus, the belt asteroids) — reachable through the planetary-phenomena
  card once a pack with centaurs is mounted. The lookup is now confined to
  the planets it describes, and centaurs use the Sun's GM.
* `tests/defensive_ffi_test.rs` pins these behaviours; the legacy harness
  suite 9 (`Defensive FFI Boundaries`) covers the remaining boundaries.

---

## 10. ΔT Provenance

`ΔT = TT − UT1` is not an ephemeris quantity and cannot be measured
astronomically from a chart date, so every value is a **model choice**. To
avoid that choice being silent, `laminar_one::time::deltat_provenance(jd_ut,
model, ephe_flag)` returns:

| field | meaning |
|---|---|
| `seconds` | the ΔT used for the conversion |
| `source` | the tier that produced it |
| `uncertainty_sec` | order-of-magnitude 1σ advisory, not a covariance |

Tiers, in priority order for the default model (Stephenson–Morrison–Hohenkerk
2020, the Swiss Ephemeris 2.10.04 default):

1. **Observed IERS**: `UT1−UTC` from the EOP table plus `TAI−UTC` steps,
   1973–2027, uncertainty ~1 ms. This is why the 2026 Moon accepted class
   exists at all: the UT1 conversion is observed, not modelled.
2. **USNO historic/predicted monthly table**, 1657–2033. The mounted
   ephemeris blob prefers this higher-resolution record when present.
3. **Astronomical Almanac annual table** (Bessel-adjusted, `SE_TIDAL_26`,
   adjusted only before `Y < 1955.5`) as the no-blob fallback inside the
   telescopic window, then the Addendum 2020 spline for `tjd < 1 Jan 1962`
   with the 1000-day `+0.379071 s` bridge to the observed era.
4. **Horizons long-term tidal parabola** before `−720` and the
   Astronomical Almanac future cubic after the table, with the
   ephemeris-consistent tidal constant (`SE_TIDAL_DE441 = −25.936`,
   `STEPHENSON_2020 = −25.82`, `SE_TIDAL_26 = −26.0`).
5. **Stephenson, Morrison & Hohenkerk (2016)**, Espenak & Meeus (2006) and
   the older classical polynomials for explicitly requested overrides /
   cross-checks. The historical codes now follow Swiss 2.10.04's own paths
   rather than fitted stand-ins: the 1984 polynomial (which carries no tidal
   term), Stephenson (1997) p. 508 with its 100-year blend onto `dt97`, the
   Morrison & Stephenson (2004) parabola/blend/table transition, and the
   shared `adjust_for_tidacc` epoch (`1955.5`, `0.000091072`). A dense sweep
   from −3000 to 2300 agrees with `swe_deltat_ex` to ≤0.05 s for models 1–4;
   the 2016 model's upstream 449 s discontinuity in the 0.1-day sliver just
   below its `−720` spline knot is deliberately not reproduced (our curve
   stays continuous there).

The 2020 model is an intentional accuracy upgrade over legacy 2.10.03:
deep-time now follows the audited long-term parabola (15,090.58 s at the
9999 BCE test sample) instead of drifting, while 1620–2035 matches Swiss
2.10.04 to 0.02 s without a blob and ~0.1 s with the mounted observed
record (the 2026 USNO UT1−UTC prediction vs the AA annual table). Pre-1962 rows deliberately differ from the legacy 2016 model, so
the legacy parity suite classifies them as `ACCEPTED` and a recorded
Swiss 2.10.04 vector table pins them in `time.rs`.

Every `FullChartAnalysis` carries the same information as `deltatSec`,
`deltatUncertaintySec`, `deltatSource` and `jdTT` (camelCase on the wire), so
the GUI, CLI and exports can label a deep-time chart with the modelled time
scale instead of presenting it as if it were measured. `jdTT` is derived as
`jd_ut + ΔT/86400`; the ephemeris itself always evaluates at TT.

---

## 11. Thread-Local Model Scoping

The legacy ABI exposes process-wide setters (`swe_set_astro_models`,
`swe_set_sid_mode`, `swe_set_topo`). PARABOLA's sidereal `LegacyCompat` path
sometimes needs a *different* precession/nutation/bias tuple or ayanamsha for
one chart only. That is what `ScopedStateGuard` is for, and it must be
thread-scoped:

* `ScopedStateGuard::enter` writes the tuple and sidereal mode into the
  **current thread's** snapshot only (`cache::set_astro_models_tls`,
  `cache::set_sid_mode_tls`) and restores the previous snapshot on `Drop`.
* It never touches the process-wide atomics. Writing them would leak a
  temporary model into every chart computed later — and into other Rayon
  workers mid-calculation, which is exactly the class of cross-thread
  contamination the parallel TLS regression test hunts for.
* Because the atomics stay put, new threads always initialise from the
  documented defaults; only explicit `swe_set_*` calls change them.
* `sidereal::tests::regression::scoped_model_guard_never_mutates_process_defaults`
  pins this by observing the defaults from a fresh thread before and after
  a guarded scope.

---

## 12. Legacy Vector Test Tolerances

`tests/ephemeris_cache_test.rs` cross-checks the engine against vectors
captured from the unpatched upstream SWISSEPH 3 DE441 `.se1` library
(2026-11-28). An earlier revision stored values produced by this engine
itself; those went stale after the ΔT / lunar-kernel changes (the deep-time
rows drifted by 0.018° for the Sun and 0.235° for the Moon while the two
engines still agreed to 2e-6°). Re-capturing from legacy keeps the test an
independent oracle rather than a golden file that has to be re-blessed after
every model change.

Bounds, and why each is not tighter:

* **Positions, telescopic era.** `1e-4 deg` (0.36″). Most bodies agree near
  `1e-7 deg`; the Moon row at 2026 is `~0.2 s` of ΔT apart because the legacy
  table predates the current IERS update. That is the accepted class, not an
  ephemeris error.
* **Deep time.** `5e-4 × speed + 1e-5 deg`. The engine uses SMH2020 plus the
  ephemeris-dependent tidal term, while legacy extrapolates a LoD-based
  formula past its table. At `+16500 CE` that leaves a ~28 s offset; since a
  constant time offset moves a body by `speed × Δt`, the bound scales with
  the reference speed (Sun 3.2e-4°, Moon 4.6e-3°). At `-12000 CE` the two
  engines agree to `2.1e-6°`; the bound there is headroom, not observed drift.
* **Chiron.** Latitude bound `5e-5 deg` and distance `5e-6 AU`: the clean-room
  Keplerian element set differs from legacy's asteroid ephemeris by ~0.1″.
* **Speeds.** `1e-4 deg/day` everywhere. The central-difference convention
  (A3) includes the light-time/aberration derivative the legacy analytic
  speed omits, so it cannot match to sub-mas/day by construction. This is the
  *more accurate* side of the pair.

The independent accuracy oracle remains `tests/horizons_reference_test.rs`
(§8), which is derived from neither engine.

---

## 13. Ephemeris-Source Parity and Accepted Classes

The parity harness classifies every deliberate difference as
`ACCEPTED: <detail> :: <reason>` and leaves zero hard failures. The current
classes:

* **Barycentric Sun.** Our mounted DE441 archive stores the `SSB→Sun` vector
  directly. Checked against Horizons (command `10`, centre `500@0`, ICRF) it
  is **0.12″** from JPL at 1985. Swiss/legacy derive the same quantity as a
  by-product of the heliocentric solve, where the ~0.008 AU residual is the
  cancellation of two ~1 AU vectors; that cancellation leaves a ~20″ error in
  the barycentric direction (19.5″ in 1985, 39″ in 1884, 6.35″ in 2023). DE441
  is the accurate side. Barycentric Moon/Earth/Mars rows differ by ~0.1″
  because DE441 and the legacy DE431 `*.se1` data differ by km-level
  planetary positions and the SSB lever arm is short.
* **Asteroidal MPC numbers.** The legacy reference tree lacks per-asteroid
  `*.se1` files and returns `-1`; our ast300/DE441 archive resolves the MPC
  number. Accepted as a reference-data gap, not a behavioural mismatch.
* **Tiny xyz states.** DE441 vs DE431 at the `1e-5 AU` level; our velocity is
  the exact time derivative while the legacy analytic speed omits the
  light-time/aberration derivative term (up to `6e-5 AU/d`).
* **ΔT pre-1962 and deep sidereal time.** Model 6 vs legacy model 5, as
  documented in §10; the reference vector table from Swiss 2.10.04 is the
  pinning oracle.
* **Polar-circle houses.** Cusps within `|lat|` 66–67° with a solstice Sun
  may differ by up to 3″ because a 5 mas Sun-declination difference is
  amplified by the singular `d(cusp)/d(dec)` there. Regularized cusps are
  returned; the CLI/UI may present whole-sign houses at extreme latitude.

### 13.1 Call-history independence and file boundaries

Swiss 2.10.04 needed two fixes (`79d3553f`, `85eb3a5d`) because its
per-century `sepl`/`semo` files overlap and the segment cache could leak a
previous file into a light-time-corrected evaluation. Laminar One does not
have that failure mode: a single packed DE441 archive is indexed per body
and segment, every lookup is a pure function of `(body, TT epoch, offset)`,
and the TLS ring is keyed by generation + segment so a stale superframe
cannot be reused. `asteroid_upper_time_limit_is_sane_and_history_independent`
also pins the related `43c9fe54` fix: at `tjd == tfend` the segment index is
clamped to the last segment instead of running past the directory (Hygiea
previously produced r = 38 AU).

### 13.2 Not yet exported

`swe_sol_eclipse_where` and the geodetic inverse of the Besselian shadow are
listed in the intent name table but intentionally not exported yet: the
global eclipse finder (`swe_sol_eclipse_when_glob`) already returns greatest
eclipse and contact times, while the geographic greatest-eclipse point needs
the full inverse solution. No GUI/CLI consumer requests it, and a partial
implementation would be worse than an honest absent symbol. `swe_split_deg`
is now implemented and pinned (§ Added).
