# Suite 4 — Refraction, AzAlt & Rise/Set: parity findings

Status: **DONE — Suite 4: 120 → 0 failures (403/403 pass, max deviation 0.23 s).**

Scope: `swe_refrac`, `swe_refrac_extended`, `swe_azalt`, `swe_azalt_rev`, `swe_rise_trans`,
`swe_rise_trans_true_hor` in `core_rust_rewrite/LaminarOne/src/houses.rs` (refraction / horizon /
rise-set section only; the house-system code above it is untouched). Harness: only the suite-2 typo
fix (`flg` → `iflag`); `run_suite_4_horizon` needed no change (no tolerance was loosened).
Eclipse code (`astrometry.rs`) does not call any of these routines. `geom.rs`
(`compute_rise_set_ut`, `compute_meridian_transit_ut`) wraps `swe_rise_trans`/`swe_azalt` and
inherits the new behaviour unchanged.

## Clean-room compliance

All OLD behaviour below was established **only** by calling the public exported API of
`parity_bench/libold_laminar.so` with chosen inputs and observing outputs (black box: the parity
harness plus ctypes probes calling `swe_refrac*`, `swe_azalt*`, `swe_rise_trans*`, `swe_calc_ut`).
No Swiss Ephemeris source, header or binary internals were opened, grepped or disassembled, and no
code or text was copied. Formulas come from published literature (Bennett 1982; Sinclair 1978/1982
as published by V. Reijs; Bomford 1980 via Patat 2011; IAU WGCCRE 2015 radii; Brent 1973 numerical
methods) and from the published Swiss Ephemeris programmer's manual (behavioural text only).
Constants fitted from black-box samples are tied to the published formula they belong to.

## Before / after (full harness, `PARABOLA_NEW_EPHE` = cleanroom ephe)

| Suite | Before | After |
|---|---|---|
| 1 Houses & Angles | 79 | 79 |
| 2 Flags & Sidereal | 262 | 262 |
| 3 Lunar Points / nod_aps | 362 | 362 |
| **4 Refraction, AzAlt & Rise/Set** | **120** | **0** |
| 5 Eclipses | 5 | 5 |
| 6 Pheno | 0 | 0 |
| 7 Fixed Stars | 7 | 7 |
| 8 Calendar / Deep time | 1 | 1 |
| 9 Defensive FFI | 0 | 0 |
| 10 MT stress | 0 | 0 |
| **Total** | **836** | **716** |

`cargo test --release` (LaminarOne): 36 passed, 2 failed — both failures
(`engine::tests::test_ecl_nut_and_chiron_no_fidat_desync`,
`sidereal::tests::regression::rayon_parallel_calls_never_leak_swed_tls_state`) are pre-existing:
identical result with the baseline `houses.rs`. (In a fresh worktree the gitignored ephemeris
binaries must be linked into `ephe/`, otherwise 8 data-dependent tests fail.)

Performance: `swe_rise_trans` 342 µs → 70 µs per call (×4.9; predicted-bracket Brent transit search
and lean culmination-window sampling); `swe_azalt` unchanged (≈8 µs incl. ctypes overhead).

## Classification of the 120 baseline failures

| Group | # | Class | Fix |
|---|---|---|---|
| `refrac_ext` refraction law (≈0.3–1.1″ near horizon), ga = 0 or P = 0 | 18 | BUG | §1 |
| … of which on the `in_alt == dip` boundary (alt 0, ga 0, APP→TRUE) | 4 | CONVENTION | §3 |
| `refrac_ext` at 1500 m, P = 1013.25: dip ignores lapse/P/T (≤ 600″) + §1 | 16 | BUG | §1, §2 |
| `azalt` with `atpress = 0` (no refraction applied) | 2 | BUG | §4 |
| rise/set twilight bits on Moon/Venus | 30 | CONVENTION | §6 |
| Hindu rising (bit 128 semantics) | 12 | BUG | §6 |
| dip wrongly applied for geopos[2] = 10 m; planet discs | 42 | CONVENTION/BUG | §6 |

### 1. `swe_refrac_extended` refraction law (BUG → fixed)
OLD (black box, residual < 1e-6″ over P∈[0,1050] hPa, T∈[−30,40] °C, a∈[−4°,89.5°]):
* base refraction R0 (arcmin) for apparent altitude a: Sinclair's low-altitude law
  `R0 = (34.46 + 4.23a + 0.004a²)/(1 + 0.505a + 0.0845a²)` (Sinclair 1978/1982, as published by
  V. Reijs, archaeocosmology.org) below a* = 17.9041°, and `R0 = 0.97′·cot a` above a*; a* is where
  the two published curves intersect, so R is continuous;
* Bennett (1982, J. Navigation 35, 255) pressure/temperature law
  `R = R0 · (P − 80)/930 / (1 + 8·10⁻⁵ (R0 + 39)(T − 10))`, applied literally (P = 0 therefore gives
  the formula's small negative refraction, exactly like OLD; `swe_azalt`/`swe_rise_trans` estimate P);
* TRUE→APP is the numerical inverse of APP→TRUE (OLD agrees with the exact inverse to ≤ 0.002″).

NEW previously used Bennett's cotangent law with the `0.06 sin(14.7R+13)` term plus a 15–18° blend.

### 2. Dip of the horizon with lapse rate (BUG → fixed)
OLD: `dip = −acos(R/(R+h)) · sqrt(1 − k)` (R = 6 378 136.6 m); dip/geometric ratio independent of h
to 1e-12; `k = K · P/T_K² · (0.0342 + L)` with L = `lapse_rate` = dT/dh (K/m), T_K = T + 273.15.
This is Bomford's (1980) terrestrial refraction coefficient as given by Patat (2011, Astron. Nachr.
332, Eq. 2): κ = (1/R)(0.252 P/T²)(34.2 + dT/dz) deg/km ⇒ k = 2Rκ = 504 P/T² (0.0342 + dT/dh); the
same `(0.0342 − lapse)` structure appears on Reijs' refraction pages. The black-box fit gives
K = 504.2016806722 = 504/0.9996 (constant to 1e-11 over P, T, L, h): the textbook 504 with a 0.04 %
normalisation, used so the dip matches exactly (504 alone would leave 0.26″ at 1.5 km, 0.7″ at 10 km).
`geometric · sqrt(1−k)` is the first-order effective-Earth-radius result (R_eff = R/(1−k)).
NEW previously ignored lapse rate, pressure and temperature (constant geometric dip).

### 3. `swe_refrac_extended` conventions (CONVENTION → match OLD; one KEEP-NEW)
* APP→TRUE: the return value is refracted when `in_alt ≥ dip`, but `dret[]` carries the refraction
  only when `in_alt > dip` (exactly on the ideal horizon: `dret = [in, in, 0, dip]`). The harness case
  `alt=0 ga=0` sits exactly on this boundary (dip = −0).
* TRUE→APP: observable iff apparent ≥ dip; otherwise the input is returned with `dret=[in,in,0,dip]`.
* Altitudes > 90° are reflected to 180° − h; any `calc_flag ≠ SE_TRUE_TO_APP` means APP→TRUE.
* KEEP NEW (OLD less robust): `geoalt < 0` and super-refraction k ≥ 1 give a NaN dip in OLD; NEW
  returns −0 (no dip) instead of propagating NaN. Not exercised by the harness.

### 4. `swe_azalt` (BUG → fixed)
OLD always uses the extended refraction (§1, not `swe_refrac`) with `geoalt = geopos[2]`, lapse 0.0065
for the dip test and, when `atpress == 0`, `P = 1013.25 · (1 − 0.0065 h/288)^5.255` (ISA troposphere;
matched to all printed digits). Negative pressures are used literally. NEW skipped refraction at
atpress = 0 and used `swe_refrac` (3″ differences near 1° altitude).

### 5. `swe_azalt_rev` (BUG, memory safety → fixed)
OLD writes exactly two outputs (documented 2-element `xin`/`xout`; `xout[2]` untouched). NEW wrote
`xout[2]`, an out-of-bounds write into the harness's 2-element buffer. Now reads/writes two values.

### 6. Rise/set/transit (all matched to OLD black box)
* Horizon refraction = extended model at the horizon height; P estimated from geopos[2] when 0.
* **No dip** for `geopos[2] > 0` with horhgt = 0 (NEW applied one: the 50–92 s London/Arctic errors).
  `horhgt` rule (dip with lapse 0.0065): reference true altitude = true(horhgt) if horhgt ≥ dip, else
  `min(horhgt, true(dip))` (so −100 selects the sea horizon); NO_REFRACTION → `horhgt` itself.
* Disc semidiameters: Sun `atan(696000 km/d)`, Moon `asin(1737.4 km/d)`, planets with the IAU WGCCRE
  2015 mean radii (Archinal et al. 2018: Mercury 2439.4, Venus 6051.8, Mars 3389.5, Jupiter 69911,
  Saturn 58232, Uranus 25362, Neptune 24622, Pluto 1188.3 km — black-box agreement < 0.01 %; the
  `swe_pheno_ut` table lists equatorial radii for some planets, so it is mirrored, not reused), Ceres/
  Pallas/Juno/Vesta as in pheno, Chiron and numbered asteroids 0 (point sources). NEW used 0 for planets.
  FIXED_DISC_SIZE: Sun at 1 AU, Moon at 384 400 km; planets unaffected. (Moon fixed size: OLD 15.536′
  vs 15.538′ here, 0.1″ ≈ ≤ 1 s; not exercised by the harness.)
* Twilight bits honoured only for the Sun and fixed stars (ignored for Moon/planets/nodes/asteroids);
  precedence astronomical > nautical > civil; twilight targets ignore horhgt/disc/refraction bits.
* Bit 128 = documented `SE_BIT_GEOCTR_NO_ECL_LAT`: geocentric position with ecliptic latitude set to 0
  (Hindu rising = 128|256|512 → geocentric β = 0 point at geometric altitude 0, verified to 1e-5°).
  Transits ignore it. NEW treated it as "geocentric horizon" without dropping β.
* Event precedence: SET > RISE > ITRANSIT > MTRANSIT > (none) RISE (NEW mishandled 0, 5, 9, 12, 13).
* Search window: the documented culmination rule (rise before the next upper culmination if below at
  t0, else between the next lower and upper culminations; set mirrored; otherwise −2), using the true
  altitude extrema with Brent refinement so grazing events between samples are not missed.

## Remaining disparities (beyond the harness; broad black-box audit)
Audit: 14 latitudes (0…±85°) × Sun/Moon/Venus/Mars/Jupiter × 13 flag sets × 51 dates (46 410 calls).
Before: 3 284 return-code mismatches + 10 843 time differences > 2 s. After: **53 + 24**.
* 24 timing cases: the Sun at 65°N near the June solstice (2–12 s; near-grazing rising/setting).
  NEW lands on the target altitude to < 0.01″; OLD misses its own target by 5–18″ at these slow
  altitude rates (≈1.5″/s). Class (c) OLD less accurate → keep NEW.
* 53 return-code cases, all Moon at |φ| ≥ 65° except one Sun case at 85°: polar window semantics.
  OLD ignores a culmination falling minutes after t0 (NEW applies the documented rule and returns −2),
  and in other cases OLD returns −2 although the documented rule admits the event about 1.1 d after t0
  (OLD's above/below-at-t0 test appears to use a different reference altitude). The documentation does
  not settle these cases; NEW follows the documented rule. Class (b) convention, open follow-up;
  not covered by the harness.
