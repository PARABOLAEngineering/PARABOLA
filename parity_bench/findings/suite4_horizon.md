# Suite 4 — Refraction, AzAlt & Rise/Set: parity findings

Status: IN PROGRESS (updated incrementally).

Scope: `swe_refrac`, `swe_refrac_extended`, `swe_azalt`, `swe_azalt_rev`, `swe_rise_trans`,
`swe_rise_trans_true_hor` in `core_rust_rewrite/LaminarOne/src/houses.rs` (refraction / horizon /
rise-set section only) plus the harness function `run_suite_4_horizon`.

## Clean-room compliance

All OLD behaviour below was established **only** by calling the public exported API of
`parity_bench/libold_laminar.so` with chosen inputs and observing outputs (black box, via ctypes
probes and the parity harness). No Swiss Ephemeris source, header or binary internals were opened,
grepped or disassembled. Formulas come from published literature and published behavioural
documentation (Swiss Ephemeris programmer's manual, behavioural text only). Constants that were
fitted from black-box samples are identified with the published formula they belong to.

Baseline (before any change, harness typo fixed): Suite 4 = 283/403 passed, **120 failed**.

## Findings so far

### 1. `swe_refrac_extended` refraction law (BUG/CONVENTION → match OLD)
OLD (black box, residual < 1e-6″ over P∈[0,1050] hPa, T∈[−30,40] °C, a∈[−4°,89.5°]):

* base refraction R0 (arcmin) for apparent altitude a:
  * Sinclair low-altitude law `R0 = (34.46 + 4.23a + 0.004a²)/(1 + 0.505a + 0.0845a²)`
    (Sinclair 1978/1982, as published by V. Reijs, archaeocosmology.org) for a below the
    crossover altitude a* = 17.9041°,
  * `R0 = 0.97′ · cot a` above a* (a* is where the two published curves intersect, so R is continuous);
* Bennett (1982, J. Navigation 35, 255) pressure/temperature law
  `R = R0 · (P − 80)/930 / (1 + 8·10⁻⁵ (R0 + 39)(T − 10))` (applied literally, so P = 0 gives the
  formula's negative refraction — OLD behaviour; `swe_azalt`/`swe_rise_trans` estimate P instead);
* TRUE→APP is the numerical inverse of APP→TRUE (OLD agrees with the exact inverse to ≤ 0.002″).

NEW used Bennett's cotangent law with the `0.06 sin(14.7R+13)` correction and a 15–18° blend:
≈0.3–1.1″ errors near the horizon and up to 0.8′ near the zenith.

### 2. Dip of the horizon with lapse rate (BUG → fix)
OLD: `dip = −acos(R/(R+h)) · sqrt(1 − k)` (R = 6 378 136.6 m), ratio independent of h to 1e-12, with
`k = K · P/T_K² · (0.0342 + L)` (L = `lapse_rate` = dT/dh in K/m, T_K = T + 273.15).
This is Bomford's (1980) terrestrial refraction coefficient as given by Patat (2011, Astron. Nachr.
332, Eq. 2): κ = (1/R)(0.252 P/T²)(34.2 + dT/dz) deg/km ⇒ k = 2Rκ = 0.504 P/T² (34.2 + dT/dz[K/km])
= 504 P/T² (0.0342 + dT/dh[K/m]); the same (0.0342 − lapse) structure appears on Reijs' pages.
Black-box fit gives K = 504.20168067 = 504/0.9996 (constant to 1e-11 over P, T, L, h), i.e. the
textbook 504 with a 0.04 % normalisation; NEW now uses 504/0.9996 so the dip matches exactly.
`dip = geometric · sqrt(1−k)` is the first-order effective-Earth-radius result (R_eff = R/(1−k)).
NEW ignored the lapse rate, pressure and temperature (constant geometric dip).

### 3. `swe_refrac_extended` boundary conventions (CONVENTION → match OLD)
* APP→TRUE: return value is refracted when `in_alt ≥ dip`, but `dret[]` carries the refraction only
  when `in_alt > dip` (exactly on the ideal horizon: `dret = [in, in, 0, dip]`, return refracted).
  The harness case `alt=0 ga=0` sits exactly on this boundary (dip = −0).
* TRUE→APP: observable iff the apparent altitude ≥ dip; otherwise input returned, `dret=[in,in,0,dip]`.
* Altitudes > 90° are reflected to 180° − h; any `calc_flag ≠ SE_TRUE_TO_APP` means APP→TRUE.
* Kept NEW behaviour (OLD less robust): `geoalt < 0` and k ≥ 1 give NaN dip in OLD; NEW returns −0
  (sea-level horizon / no dip) instead of NaN.

### 4. `swe_azalt` (BUG → fix)
OLD always uses the extended refraction of §1 (not `swe_refrac`) with `geoalt = geopos[2]`,
lapse 0.0065 and, when `atpress == 0`, the barometric estimate
`P = 1013.25 · (1 − 0.0065 h / 288)^5.255` (ISA troposphere; matched to all printed digits).
Negative pressures are used literally. NEW skipped refraction when atpress = 0.

### 5. `swe_azalt_rev` (BUG, memory safety)
OLD writes exactly two outputs (xout[2] untouched, documented 2-element arrays); NEW wrote
`xout[2]`, an out-of-bounds write into the harness's 2-element buffer. Fixed to read/write 2 values.

### 6. Rise/set conventions (OLD black box)
* Horizon refraction = extended model (§1) at the horizon height, P estimated from geopos[2] when 0.
* **No dip** for `geopos[2] > 0` with horhgt = 0 (NEW applied one → 50–92 s at London/Arctic).
  `horhgt` rule (dip with lapse 0.0065): target = true(horhgt) if horhgt ≥ dip, else
  `min(horhgt, true(dip))` (so −100 selects the sea horizon); NO_REFRACTION → target = horhgt.
* Disc semidiameters: Sun `atan(696000 km/d)`, Moon `asin(1737.4 km/d)`, planets use IAU mean radii
  (Mercury 2439.4, Venus 6051.8, Mars 3389.5, Jupiter 69911, Saturn 58232, Uranus 25362,
  Neptune 24622, Pluto 1188.3 km — Archinal et al. 2018), main-belt asteroids non-zero, Chiron and
  numbered asteroids 0. NEW used 0 for planets. FIXED_DISC_SIZE affects Sun/Moon only (mean distance).
* Twilight bits honoured only for the Sun and fixed stars (ignored for Moon/planets); precedence
  astro > nautical > civil; twilight targets ignore horhgt/disc/refraction bits.
* Bit 128 = documented `SE_BIT_GEOCTR_NO_ECL_LAT`: geocentric position with ecliptic latitude set to 0
  (Hindu rising = 128|256|512). Transits ignore it. NEW treated it as "geocentric horizon" only.
* Event precedence: SET > RISE > ITRANSIT > MTRANSIT > (none) RISE.
* Documented search window: a rise is returned only before the next upper culmination (if below at
  t0) or between the next lower and upper culminations (if above); mirror rule for set; else −2.
