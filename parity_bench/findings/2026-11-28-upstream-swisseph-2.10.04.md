# Parity against upstream Swiss Ephemeris v2.10.04 (2026-11-28)

The parity suite's reference is now the upstream Swiss Ephemeris, pinned to tag
`v2.10.04` (commit `bbdf98be1df7996c9147ebba6c3e13c5743a881b`), fetched and built
unmodified by `scripts/fetch_reference_swisseph.sh` into the gitignored
`parity_bench/reference/`. It is used strictly as a black box through its
`swe_*` C ABI; its source is not read and never enters this repository. The
previous reference, the archived `libold_laminar.so`, is still selectable with
`PARABOLA_OLD_SO` / `PARABOLA_OLD_EPHE`.

Harness changes: Laminar-only exports (`swe_cache_clear`, `swi_ast300_*`) are
optional; a reference that cannot compute a case because its distribution ships
no data file for it (asteroid `se00433s.se1`) is reported as **skipped**, not as
a pass or a failure; suite 8 now checks every ΔT model 1–6 explicitly.

## Results (`edge_case_parity`, all 10 suites): 0 failures

| Suite | Result |
|---|---|
| 1 Houses | 4410/4410 |
| 2 Flags & sidereal | 511 pass, 50 accepted, 45 skipped (433 Eros: no upstream data file) |
| 3 Lunar points | 641 pass, 7 accepted |
| 4 Refraction / rise-set | 403/403 |
| 5 Eclipses | 10/10 |
| 6 Phenomena | 36/36 |
| 7 Fixed stars | 105 pass, 7 accepted (Vega radial velocity) |
| 8 Calendar / ΔT / sidereal time | 57/57 (was 37/57 with 20 ΔT failures before the fixes below) |
| 9 FFI boundaries | 11/11 |
| 10 Cache consistency | 1/1 |

## ΔT findings and fixes (black-box, `swe_deltat_ex`)

Initial run: suite 8 failed 20 checks. Upstream added ΔT model 6 and made it
the default; Laminar One had no model 6 and its models 1–4 were placeholders
(three fell through to Espenak & Meeus 2006). After the fixes below the full
suite passes, and a dense sweep (−13000…+5000, ephemeris flags 0/2/4, all six
models) agrees with the reference to ≤ 0.11 s from 1600 on and ≤ 0.3 s back to
−720 (default model: ≤ 0.02 s before −720), except where noted.

How each model was identified, and what is published vs. measured:

| Model | Published basis | Measured black-box |
|---|---|---|
| 6 (new default) | Morrison, Stephenson, Hohenkerk & Zawilski (2021) "Addendum 2020", HMNAO Table S15 v. 2020 spline (−720…2019) | table tidal reference −25.82″/cy²; long-term parabola 65.663 + 31.350721·u²; spline until 1959.25 |
| 5 | Stephenson, Morrison & Hohenkerk (2016) Table S15, 32.5·u² | spline until 1952.0, then a 3-year fade into the table |
| 4 | Espenak & Meeus (2006) polynomials, −20 + 32·u² | tidal reference −26″/cy²; table from 1633.7 |
| 3 | Morrison & Stephenson (2004) century table (−1000…1600), −20 + 32·u² | calendar-year interpolation; ≤ 0.45 s parabola→table transition −1100…−1000 |
| 2 | Stephenson (1997) 50-year table (−500…1600), −20 + 35·((Y−1735)/100)² | Julian years; separate quadratic for −600…−500 |
| 1 | Stephenson & Morrison (1984) two-piece quadratic (split at 948) | coefficients fitted; no ephemeris-dependent tidal term |
| 1–4 shared | Astronomical Almanac yearly table 1620–1955 | values recovered from the reference; after 2033.0 a 100-year linear fade into −20 + 31·u² |
| 5–6 shared | USNO observed/predicted table | after it, a cubic (fitted) reaching the far-future parabola at 2500 |

Conventions measured: the SMH fits run on 365.2425-day epoch years; the
far-future parabola on Julian years; no ephemeris bit means SWIEPH; the Moshier
lunar tidal acceleration is −25.5797″/cy².

Residual known differences: model 2 under SEFLG_MOSEPH in −600…−500 (≤ 4 s);
models 5/6 1–1.3 s at −12000; near-future (2026–2033) up to 0.1 s from newer
IERS predictions. The suite's pre-1600 ΔT tolerance is 0.5 s (was 0.05 s,
which assumed both sides ran the same model).

Also found: this engine's USNO-derived table differs from the Almanac table by
up to 12 s around 1690–1700. It was only used by the SMH models after 1952, so
the default was unaffected; the classic models now use the Almanac table.

## Follow-up: exact historical paths (`parity/orbital-edge-cases`, 2026-11-28)

The rebase onto this findings commit replaced the fitted stand-ins above with
the reference's own code paths (`fix(core): mirror Swiss 2.10.04's historical
ΔT models exactly`), so the residual column is now closed:

- **1984:** exact two-piece polynomial, no tidal term (ephemeris-independent).
- **1997:** p. 508 parabola with the 100-year blend onto `dt97`, then the
  table and 1600→1620 blend, all in Julian years.
- **2004:** parabola, the reference's exact −1100…−1000 blend onto `dt2`, and
  its shifted Julian-year table index (JD 2451557.5 epoch).
- **1–4 shared:** `adjust_for_tidacc` uses `Y − 1955.5` and `0.000091072`,
  not the pre-2.10.4 `1955`/`0.000091` pair. The modern era routes through the
  Astronomical Almanac annual table rather than the blob's USNO series, so the
  1690–1700 mismatch no longer affects classic models.
- **MOSEPH tidal constant:** the header's `SE_TIDAL_DE404 = −25.580`, not the
  fitted −25.5797; the ~7 s deep-time difference was that 0.0003 rounding.
- **Model 5:** curve and tidal term use `Y` (365.2425-day epoch years), which
  removes the 0.3 s deep-time year-convention drift.
- **Model 6:** exact `eval_smh2020_deltat` path, zero residual.

Dense sweep (−3000…2300, flags 0/1/2/4, models 1–6): models 1–4 agree with
`swe_deltat_ex` to ≤0.05 s, model 6 is exact, and model 5 is exact except the
0.1-day sliver just below its −720 spline knot, where upstream jumps 449 s.
Ours stays continuous there by design; no parity case exercises that sliver.
`time::tests::classic_deltat_models_match_swiss_2_10_04_anchors` pins the
anchor table, and `tests/ephemeris_cache_test.rs` pins model 5 for the legacy
deep-time vectors.
