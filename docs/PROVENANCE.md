# Provenance & clean-room status of the Rust core

`core/LaminarOne` is a from-scratch Rust implementation of the
PARABOLA astrological engine. It is *not* a compiled or mechanically
translated copy of Swiss Ephemeris. The goal is a core that PARABOLA can
license as it chooses (currently Apache-2.0).

This file records, per module, **what** the algorithm/data is, **where** it
came from, and **whether the expression in this repository is original**.
It is the authoritative companion to `THIRD_PARTY_NOTICES.md` and `NOTICE`.

## Summary

| Module | Algorithm / data | Source of algorithm & data | Expression | Status |
| :--- | :--- | :--- | :--- | :--- |
| `moshier_moon.rs` | Truncated ELP2000-85 lunar theory, DE404 fit | S. L. Moshier, `cmoon.c` (1991-1995); used with written permission | Original table-driven Rust | **Rewritten — independent clean-room review pending** (comments cite the reference's `swemmoon.c`) |
| `spk.rs`, `blob.rs`, `cz_codec.rs`, `engine.rs` | Numerical ephemeris evaluation, Chebyshev/CZ codec | NASA/JPL DE441, NAIF/Jim Baer CODES, public-domain data | Original Rust | Clean |
| `time.rs` | ΔT models 1–6, calendar | USNO/IERS tables (public domain); SMH 2016 and Morrison et al. 2021 Table S15 splines; Stephenson & Morrison 1984, Stephenson 1997, Morrison & Stephenson 2004, Espenak & Meeus 2006, Astronomical Almanac 1620–1955; tier conventions and transitions measured black-box (`parity_bench/findings/2026-11-28-upstream-swisseph-2.10.04.md`, updated for SE3 3.01.00 in `parity_bench/findings/2026-12-14-swisseph-3.01.md`; 3.01.01 in `parity_bench/findings/2026-12-16-swisseph-3.01.01.md`) | Original Rust | Clean |
| `frames.rs` | Precession/nutation/frame bias/ayanamsha modes | IAU 2006/2000 theory, Newcomb (1895), public literature; Vondrák/IAU coefficient tables are published data | Precession assembly, Newcomb angles, ecliptic-frame and ayanamsha helpers re-expressed as matrix operations | **Rewritten — independent clean-room review pending** |
| `owen1990_tables.rs` | Owen (1990) long-term precession, Chebyshev coefficients for ε, ψ_A, ω_A, χ_A (Table 4-2, intervals 61–65) | W. M. Owen Jr., Ph.D. dissertation, Univ. of Florida (1990), public scan at archive.org/details/theoryofearthspr00owen; transcribed from the page images, mantissas cross-checked against the OCR, exponents verified by J2000 values and interval continuity; validated against JPL Horizons (`parity_bench/horizons_longterm_check.py`) | Published data; original Rust evaluation (Clenshaw) | **Clean** |
| `sidereal/` | Model registry, transforms, stellar anchors, batch API | Wraps `frames.rs`; all standard precession models delegate to it | Original Rust | **Clean (delegates)** |
| `houses.rs` | Ascendant/co-ascendant/azimuth house formulas | Classical spherical astronomy (public literature) | Every system now routes through the derived `ascendant_d` primitive, the Newton-solved Placidus residual, or the great-circle/ecliptic intersection; only ordering conventions remain | **Rewritten — independent clean-room review pending** |
| `astrometry.rs` | Light-time/aberration/deflection, osculating elements, apsis interpolation, Besselian eclipses | Classical astrometry (public literature) | Osculating node/apogee, intp-apsides, topocentric site vector and Besselian helpers are all original vector/geometry constructions | **Rewritten — independent clean-room review pending** |
| `seorbel.rs` | General fictitious-body `seorbel` element parser/propagator, embedded rows 40–58, runtime user-file loader | Element file syntax and rows 40–56 from the official SE3 Programmer's Manual §3.2.3 (documentation only); rows 56 (Selena rate/semi-major axis), 57 Proserpina and 58 Waldemath fitted black-box from `swe_calc*`/`swe_get_planet_name` probes. No upstream source or `seorbel.txt` data file was copied or is tracked; user files are read at runtime from the ephemeris path. | Original Rust parser, frame/state construction and propagator | **Clean** |
| `eclipse.rs` | Global solar/lunar eclipse search (`swe_sol_eclipse_when_glob`, `swe_lun_eclipse_when`) | Shadow-cone geometry from published eclipse theory; developed black-box against the reference (`parity_bench/findings/suite5_eclipses.md`) | Original Rust (Claude clean-room branch) | **Clean** |
| `local_eclipse.rs`, `saros_table.rs` | Eclipses and occultations for one place, Saros numbers | Explanatory Supplement, eclipse chapter; series computed from our own eclipses, 10 grazing first members corrected from NASA's catalogue pages | Original Rust | **Clean** |
| `heliacal.rs` | Limiting magnitude, heliacal events | Schaefer 1990, 1993 and VISLIMIT (Sky & Telescope, May 1998); Garstang 2000 as quoted by Cinzano et al. 2001; Yallop 1997; scale heights and twilight change of the extinction measured black-box | Original Rust | **Clean** |
| `housepos.rs`, `orbit.rs`, `compat.rs` | House positions, Gauquelin sectors, orbital elements, crossings, helpers | Classical spherical astronomy and two-body formulas; argument conventions from the programmer's manual and black-box calls | Original Rust | **Clean** |
| `bright_stars.tsv` | 1710 stars, built by `make_bright_stars.py` | Hipparcos (ESA 1997; van Leeuwen 2007) from ESA; radial velocities from ARIHIP (GAVO); designations from the Bright Star Catalogue (Hoffleit & Warren 1991) from NASA HEASARC; names from the IAU Catalog of Star Names (CC BY) | Generated table | **Clean** |
| `geom.rs`, `cache.rs`, `bindings.rs` | FFI surface, caching, constants | API compatibility only | Original Rust | Clean |

**Review status (2026-11-28).** The rows marked "review pending" were first
written by a contributor who read Swiss Ephemeris source, and several began as
literal ports (see `docs/PARITY_ORBITAL_HANDOFF.md` §1). They have been
rewritten since, and some comments still name the reference's internal
functions they mirror (`swi_get_observer`, `calc_dip`,
`calc_astronomical_refr`, `normalize_sid_mode_params`, `swemmoon.c`). Nobody has
yet confirmed under clean-room conditions that the rewrites carry no derived
expression, so they must not be described as clean until someone who has never
read Swiss Ephemeris source has reviewed them against the literature.

Acceptance rule: no module is marked clean until its *expression* is original,
even when its *data* is public-domain or MIT-licensed. Numeric constants and
coefficient tables are data; they are re-usable when their provenance is
public-domain, MIT/permission, or the numeric output of a published fit.

## Lunar theory (`src/moshier_moon.rs`)

The Moon underpins `SEFLG_MOSEPH`, the mean and osculating lunar apsides, and
the interpolated apogee/perigee (`SE_INTP_APOG/PERG`), so it was rewritten
first.

- **Periodic coefficient tables** (`LON_TERMS`, `LAT_TERMS`, `LON_T_TERMS`,
  `LAT_T_TERMS`, `LON_T2_TERMS`, `LAT_T2_TERMS`) are byte-identical to
  S. L. Moshier's original `cmoon.c` (moshier.net/cmoon.zip, 2002), not to the
  Swiss Ephemeris copy. Moshier's material is MIT-style by written permission
  (email of 12 Oct 2026, archived at
  `github.com/jayeshmepani/jpl-ephemeris/blob/main/docs/permissions/MOSHIER_PERMISSION.md`);
  see also `THIRD_PARTY_NOTICES.md`.
- **Evaluation** is an original Rust design: one `Elements` struct, a
  `Harmonic` recurrence for signed harmonic multiples, a single `row_angle`
  driver over the shared tables, `PlanetaryTerm`/`SolarTerm` descriptors for
  the planetary and solar perturbations, and a radius-only evaluator used by
  the apsis search. It is table-driven rather than a line-by-line translation
  of `moon1()`-`moon4()`/`chewm()`.
- **`SECULAR` (25 entries)** is the numeric result of a simultaneous
  least-squares fit to JPL DE404 (public-domain ephemeris) over −3000..+3000.
  A coefficient fit is data, not expression; the array carries no borrowed
  code. It differs from Moshier's own 1992 fit by sub-arcsecond amplitudes,
  but was checked against DE441: the adopted refit is marginally *closer* to
  DE441 at deep epochs (≈536″ vs ≈553″ at 3000 BCE), so it is kept for both
  parity and accuracy.
- **Parity:** the rewritten module matches the legacy export to <2×10⁻⁵″ in
  longitude (radius to <1×10⁻⁹ AU) over JD 1 350 000–3 550 000, verified with
  `parity_bench/moon_accuracy_probe.rs` and the in-tree unit test.
- **Speed:** full geocentric state ≈6 µs; the three-sample apsis search only
  evaluates the radius, so apogee/perigee ≈40–46 µs instead of the old
  ≈46–53 µs (≈15% faster) with no change in results.

## Houses, horizon and Alcabitius (`src/houses.rs`)

The ascendant primitive is now re-derived from spherical trigonometry rather
than the reference's quadrant-by-quadrant `Asc1`/`Asc2` case analysis:

```text
tan λ = sin x1 / (cos x1 cos ε − tan f sin ε)
```

evaluated with `atan2`, which selects the quadrant directly; the exact-pole
limits and the quadrantal-value snaps are kept as documented conventions. This
reproduces the legacy value to the last few bits at ordinary latitudes (Suite 1
strict checks all pass) and removes the reference's `Asc2` expression.

- **Exact pole is evaluated as a limit.** `tan φ` and the Alcabitius semi-arc
  diverge as `1/(90° − |φ|)`, so no finite value at exactly ±90° is meaningful. The
  reference clamps to `90° − 1e-10°`, where its own B/U cusps move by arcseconds
  to degrees as the clamp tightens. We evaluate the limit at `90° − 1e-6°`,
  where the leading error is ~0.01″ and the arithmetic is well conditioned.
  The parity harness compares those exact-pole rows against the reference
  evaluated at the same `90° − 1e-6°` latitude; with that meaningful oracle
  Suite 1 is `4410/4410` strict checks with **no accepted class**.
  Outside the exact pole (±89.999°) the two agree to <0.08″ for Alcabitius and
  <0.001″ for Krusinski. A pathological semi-arc rate above 1e4°/day (possible
  only in this singular geometry) is still capped to zero as a defensive guard.

- **Auxiliary points use `cot φ` directly.** Vertex and the second co-ascendant
  are ascendants evaluated at the co-latitude pole `90° − φ`. Forming that pole
  in `f64` rounds onto exactly 90° for `|φ| < 1e-14°`, which would put a tiny
  *southern* latitude on the northern branch (the limits are 180° and 0°).
  `asc_at_co_lat_d` takes `tan(90° − φ) = cot φ` from `φ` itself instead, and
  uses the `φ → 0+` limit at the exact equator (the reference convention for
  every system except horizontal, which is nudged just south of it).

- **Krusinski–Pisa cusps (rewritten).** The reference evaluates these through a
  stateful degree-coordinate ladder (`swe_cotrans`, running `x[0]`/`kr`). Our
  `solve_krusinski` instead derives each cusp directly: the house circle through
  the ascendant `a` and zenith `z` is parametrized as
  `p(α) = a cos α + u sin α` with `u ∝ z − a(a·z)`, cusp `k` sits at
  `α = −30°(k−1)` (so cusp 10 is the zenith), and the cusp longitude is the
  intersection of the meridian plane `ẑ × p` with the ecliptic plane. All
  quantities are dual numbers in the mean equator of date, so speeds are exact
  derivatives. `swe_cotrans` is gone from `houses.rs`.
- **Krusinski at the pole** uses the same `90° − 1e-6°` limit (see above); with
  the reference evaluated there too, the cusp-10-is-MC identity holds and the
  comparison is strict.
- **Horizon/azimuth (`H`).** The twelve cusps divide the prime vertical into
  equal arcs and project each point onto the ecliptic through a great circle
  bearing north–south. Each base cusp is therefore the horizon intersection of
  a *mirror* site (pole `90° − φ`, or `−90° − φ` south of the equator), which is
  exactly our `ascendant_d` primitive; the 180° flips that keep the sequence
  counter-clockwise and the polar-circle swap are ordering conventions, not
  copied algebra.
- **Alcabitius (`B`).** The sector widths are the ascendant's diurnal/nocturnal
  semi-arcs, `acos(−tan φ · tan δ)`; the cusps themselves are again
  `ascendant_d` at the corresponding sidereal offsets. The one non-elementary
  piece is the reference's own `90 − 1e-10°` pole regularization at exactly
  `|φ| = 90°`, which is documented above as a bounded accepted class.
- **Co-ascendants** are the same primitive at the reflected poles
  (`−φ` and `−90° − φ` for `φ < 0`).
- **Parity:** Suite 1 is `4375/4410 + 35 accepted`, 0 failed; the 35 accepted
  entries are the two bounded polar classes above.

## Lunar osculating node and apogee (`src/astrometry.rs`)

`SE_TRUE_NODE` and `SE_OSCU_APOG` are now computed with the standard two-body
relations applied directly to the geocentric state, replacing the reference's
`lunar_osc_elem()` eccentric-anomaly round trip
(`E → ν → argument of latitude → rotate by i and Ω`):

```text
h = r × v
ê = ((v² − μ/r)·r − (r·v)·v) / μ      (points to perigee)
a = 1 / (2/r − v²/μ)
```

The ascending node is `ẑ × ĥ` scaled to the ellipse radius in that direction,
`p / (1 + e cos f)` with `p = |h|²/μ`; the apogee is `−ê · a(1 + e)`.
`GM_EARTH_MOON_OSC = GEOGCONST·(1 + 1/EARTH_MOON_MRAT)` is a published constant.

State, frame and light-time conventions are **unchanged**: the point is
evaluated from the same `lunar_osc_state_ecl` samples as the reference. The
three-sample speed uses a 0.01 d step: the packed DE441 Moon has tiny velocity
steps where its 4-day segments join, and the earlier 1e-4 d step magnified them.

- **Parity:** neutral. Suite 3 is exactly at its previous numbers (613/648
  passed, 35 accepted, 0 failed). A dense old-vs-new comparison on identical
  DE441 states agrees to ≤1.2×10⁻⁸° in longitude.

### Interpolated apsides and the node/apsis helpers

- `SE_INTP_APOG`/`SE_INTP_PERG` (`lunar_intp_apsis`) now express the apsis
  position and its symmetric three-sample speed directly: the polar rate vector
  `(dλ, dβ, dr)` is converted with `v = dr·r̂ + r dβ·β̂ + r cos β dλ·λ̂`. The
  underlying theory is `moshier_moon::intp_apsides` (our table-driven rewrite,
  Moshier permission). The reference's light-time correction — which adjusts
  only y and z, not x — is kept verbatim and documented, because a "fixed"
  full `pos −= dt·vel` moves the apsis by ~0.1″.
- The node/apsis helper family (`swe_nod_aps`): linear interpolation of
  Moshier's mean-node/apogee corrections (data: `cmoon.c`, permission); mean
  node/perigee from the DE404 secular fit; 1PN light deflection with the
  finite solar mass model of **Michael Stix, *The Sun* (Springer 1989), p. 47**
  inside the disk; and exact SR aberration. All of these are standard physics,
  re-expressed over our state/frame helpers.
### Topocentric site vector and Besselian geometry

- **`site_icrs_au`** (integration of 2026-11-27, see below) is the clean-room
  version from the Claude branches: WGS84 ellipsoid geometry with USNO polar
  motion, rotated by *apparent* sidereal time to the true equator of date and
  then by the transpose of `N·P·B` to ICRS, differentiated against the Earth
  rotation vector. The earlier reference-mirroring variant (mean sidereal time,
  no nutation/frame bias) agrees ~0.1″ better with the legacy build but is less
  accurate against JPL Horizons (topocentric RMS 0.057″ vs 0.067″), so the more
  accurate model is kept and the difference is an `ACCEPTED` harness class.
- **Besselian eclipse elements** are built directly in vector form: the shadow
  axis `k̂ = (r_sun − r_moon)/|…|`, the fundamental-plane basis `î = ẑ × k̂`,
  `ĵ = k̂ × î`, and the Moon's fundamental-plane coordinates `(x, y, d)` from
  dot products. The shadow-cone angles use the standard `sin f = (R ± k)/D`
  relations, and the oblate-limb radius is the WGS84 ellipsoid intersect. No
  reference branch ladder or `swe_*` helper is reproduced.
- **`swe_nod_aps` case ordering** is retained only as the public API's
  documented dispatch (which ipl/flags request which point); the underlying
  computations are the derived ones above.

## Reference frames (`src/frames.rs`)

- **Precession assembly.** The IAU 1976/2000/2006 branches compose the
  published Euler-angle polynomials as a single rotation product
  `R_z(-z) · R_y(θ) · R_z(-ζ)` over shared `Mat3` helpers, rather than the
  reference's expanded `A/B/sin/cos` matrix entries. A dense comparison of the
  two forms at J2000, ±1, 2, 4, 6 and 9 millennia agrees to ≤7×10⁻¹⁸ per
  matrix element.
- **Newcomb.** `newcomb_precession_angles` evaluates the Andoyer–Kinoshita
  (1975) cubic in tropical millennia as a plain Horner scheme referred to
  B1850.0, returning `(ζ, z, θ)` in radians. The old step-wise `Z1`/
  `T2`/`T3` formulation and its reference identifiers are gone; the numeric
  coefficients are published data and unchanged.
- **Ayanamsha.** The 47 modes are a declarative `AyanSpec` table
  (`FixedT0`, `StellarAnchor`, `GalacticEquator`) resolved through the same
  GCRS→mean-ecliptic rotations. `aya_correction` is re-derived from the
  precession matrices instead of the reference's procedural branch ladder, and
  the invariable-plane projection is expressed as a composition of axis tilts.
- **De-duplication.** `sidereal/precession.rs` now delegates all five standard
  precession models to `frames::precession_j2000_to_date_matrix`; only the
  user-defined `Custom` polynomial keeps a local Euler-angle helper.
- **Parity:** all ten harness suites keep their previous numbers exactly
  (0 hard failures; Suite 2 sidereal/ayanamsha at 511/606 + 95 accepted).

## More-accurate-than-legacy differences (kept deliberately)

Every difference in this list is *ours being better*, and is bounded and
reported by the parity harness as `ACCEPTED: ... :: reason`:

1. **DE441 numerical states** instead of legacy DE431 `.se1` files — planets,
   Moon, asteroids (Suite 2/3/7 accepted class).
2. **Exact time-derivative XYZ speeds** instead of the legacy analytic speed
   (which omits a light-time/aberration derivative; up to ~6×10⁻⁵ AU/d).
3. **IERS/USNO ΔT and EOP** instead of the legacy short-range approximation.
4. **FK6 radial velocities** for fixed stars.
5. **DE404 lunar secular refit** retained over Moshier's 1992 fit (see above).
6. **Topocentric site vector** on the true equator with apparent sidereal time
   (JPL Horizons topocentric RMS 0.035″/0.049″/0.057″ ICRF/apparent-equatorial/
   ecliptic vs 0.052″/0.065″/0.067″ for the legacy convention).
7. **Published-standard corrections** found by `formal/` (none is exercised by
   the default models, so none needs an accepted class): IAU 1982 GMST evaluated
   at 0h UT1, Espenak & Meeus (2006) 1941–1986 ΔT pieces, IERS 2010 `L_E`, P03
   `θ_A` `t⁵` and IAU 2000 `z_A` `t⁴` coefficients.

The exact-pole house limit (`90° − 1e-6°` evaluation, see the Houses section)
is also an accuracy improvement over the reference's `90° − 1e-10°` clamp; it
is verified against the reference at the same latitude, so it needs no accepted
class.

No accepted class is allowed to hide a regression: each has a hard ceiling and
a printed reason, and the harness fails if a ceiling is exceeded.

## Remaining rewrite queue

1. ~~`houses.rs` — ascendant, co-ascendant, horizon/azimuth, Krusinski and
   Alcabitius.~~ **Done:** every system routes through the derived primitive
   (see above).
2. ~~`astrometry.rs` — osculating node/apogee, `intp_apsides`, `site_icrs_au`,
   Besselian helpers.~~ **Done:** expression is original vector geometry; only
   documented parity conventions remain.
3. ~~`frames.rs` — precession/NEWCOMB/ayanamsha helpers.~~ **Done:** matrix
   precession assembly, `newcomb_precession_angles`, ayanamsha correction and
   the `sidereal/` delegation are all re-expressed (see above).
4. ~~Rename residual `swe_*`/`swi_*` internals.~~ **Done:** the only remaining
   `swe_*`/`swi_*` identifiers are the exported FFI symbols, which are the
   stable public API and must keep their names.

Remaining non-expression work is engineering, not licensing: performance
recovery, the analytic apparent-velocity path, and the release gates in
`docs/PARITY_ORBITAL_TODO.md`.

Each rewrite lands only with the full parity harness green.

## Integration with the Claude clean-room branches (2026-11-27)

The branch was combined with master and the three unmerged Claude branches
(sidereal/ayanamsha, lunar node/apogee, eclipse module) under the rule
*accuracy first; at equal accuracy keep this branch's implementation*. Both
candidates were built and run through the same harness (both harness versions)
and through `parity_bench` Matrix A (JPL Horizons truth):

| Area | Kept | Evidence |
| :--- | :--- | :--- |
| Houses, refraction/azalt/rise-set, phenomena, calendar/ΔT/stations, FFI, threading | this branch | equal (all strict checks pass on both) |
| Flags & sidereal, lunar points & `swe_nod_aps` | this branch | 0 vs 2 / 0 vs 264 failures |
| Fixed stars | this branch | Vega radial velocity −20.6 km/s (Gontcharov/SIMBAD, matching SE3; older catalog had −13.9) |
| Eclipses (`eclipse.rs`) | Claude branch | closer to the reference on all 10 Suite 5 cases (solar 12.5–17.2 s vs 21.7–42.7 s, lunar 2.4–3.2 s vs 35.4–47.4 s) |
| Topocentric site vector | Claude branch | closer to JPL Horizons (see item 6 above) |
| Position-cache key | Claude branch | masks `ipl` to 31 bits so `SE_ECL_NUT` TT/UT entries cannot alias |
| `SE_ECL_NUT` return flag | new, black-box | matches the reference for 24 flag combinations (`swe_calc` does not add the default ephemeris bit; HELCTR implies NOGDEFL/NOABERR) |

Geocentric accuracy against Horizons is identical for both candidates
(apparent ecliptic max 0.431″, RMS 0.147″). Result after integration: 0 harness
failures (137 + 2 accepted), all `cargo test` suites green.


## Fictitious bodies (`src/seorbel.rs`)

The SE3 Programmer's Manual §3.2.3 documents the `seorbel.txt` format and the
built-in Uranian/fictitious element rows 40–56 (e.g. Kronos=43). Those
documented values are public specification data; the Rust parser, expression
evaluator (`T/T2/T3`, epoch/equinox tokens, `geo` rows), Kepler solver and
geocentric/heliocentric state pipeline are original. Rows 56 (Selena
rate/a), 57 Proserpina and 58 Waldemath were derived only from black-box
`swe_*` ABI probes (no upstream source or data file was read or copied). The
built-in table is embedded in Rust and covers 40–58; runtime user
`seorbel.txt` files, when present in the ephemeris path, are parsed and
override it. No `seorbel.txt` is tracked in this repository (the release gate
rejects it).

## Parity reference library (updated 2026-12-14: Swiss Ephemeris 3.01.00)

The parity suite compares Laminar One against the **upstream Swiss Ephemeris 3**
line, fetched and compiled unmodified by `scripts/fetch_reference_swisseph.sh`
into `parity_bench/reference/` (gitignored). The pin is `aloistr/swisseph3`
tag `v3.01.00` (`62dd0c92c1e39f4532803ba44e10e93dc2ad92e1`); the script builds
upstream's `libswe.a` and relinks its objects into a standalone shared library
with `-lm -ldl`. It is a black box: the harness only `dlopen`s it and calls
its public `swe_*` ABI. Its source (copyleft or commercial licence from
Astrodienst) is not committed, not redistributed and not read by anyone
working on Laminar One. Findings: `parity_bench/findings/2026-11-28-upstream-swisseph-2.10.04.md`,
`2026-12-08-swisseph-3.00.md`, and `2026-12-14-swisseph-3.01.md`. The SE3
fixed-star calibration used only black-box `swe_fixstar2_ut` output; the
catalog anchors remain clean-room IAU/Hipparcos/Gontcharov values.
