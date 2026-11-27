# Suite 1 — Houses & Angles Adversarial: parity findings

Scope: `core_rust_rewrite/LaminarOne/src/houses.rs` (house-system part only) and
`run_suite_1_houses` in `parity_bench/edge_case_parity.rs`.
NEW = clean-room LaminarOne `.so`; OLD = `parity_bench/libold_laminar.so` (reference, used strictly as a
black box through its public C ABI).

## Result

| Suite | before | after |
|---|---|---|
| 1. Houses & Angles Adversarial | 79 failed (4331/4410) | **0 failed (4410/4410)**, max residual 0.083" |
| 2–10 | 262 / 362 / 120 / 5 / 0 / 7 / 1 / 0 / 0 | unchanged |

The 79 failures fell into three classes (H-EQ 16, B-POLE 31, U-POLE 32). Dense black-box sweeps outside
the harness grid found four more items (AUX-EQ, H-TROPICS, ARMC-RATE, U-EXACT), which are fixed too, plus
several residuals that need no code change (see "Residuals").

## Method (clean-room)

All evidence below comes from calling the public functions `swe_houses_ex2`, `swe_houses_armc_ex2`,
`swe_calc_ut` and `swe_julday` of both libraries with chosen inputs and comparing outputs (Python `ctypes`
probes, `dlopen(RTLD_LOCAL)` of each `.so`, the same approach the harness uses). No reference source,
header or binary internals were opened, grepped or disassembled. The geometry comes from the standard
definitions of the house systems and spherical astronomy. Probe recipe (condensed):

```python
lib = ctypes.CDLL(path, mode=os.RTLD_LOCAL | os.RTLD_NOW)
c, a, cs, as_ = (c_double*37)(), (c_double*10)(), (c_double*37)(), (c_double*10)()
rc = lib.swe_houses_armc_ex2(armc, lat, eps, ord(hsys), c, a, cs, as_, err)   # or swe_houses_ex2(jd, iflag, lat, lon, ...)
```

Sweeps used: 32 latitudes (±90, ±89.999999, polar circles ±66.5/66.6, tropics ±23.4/23.5, ±20, ±10, ±5,
±1, ±0.001, 0, −0.0, …) × 360–720 ARMCs for every system `PKORCEVWNXHTBMUQYIADSLFG`; `swe_houses_ex2`
over 7 dates (1600–2100) × 17 latitudes × 5 longitudes × {trop, sidereal, nonut, sidereal+nonut}.

---

## Class H-EQ / H-TROPICS — horizontal system `'H'` near the equator (16 harness failures)

**Symptom.** At lat = 0, `ascmc[6]` old = 360 / new = 180 and `cusp[1]` old = 180 / new = 0. The cusp
speeds were completely different, e.g. `cspd[2]` 1554 vs 225 °/day. The harness samples only lat = 0, but
a sweep showed that NEW disagreed with OLD across the whole tropical band |φ| < ε: 7/360 ARMCs at ±23.4°,
66/360 at ±20°, 132/360 at ±10°, 180/360 at ±0.001°, and 360/360 at 0. Everything matched for |φ| ≥ ε.

**Geometry.** The horizontal house circles are the vertical circles through zenith and nadir at 30°
azimuth steps. They are *exactly* the Campanus house circles of a fictitious observer F whose zenith is
the equator-ward meridian point of our horizon (our S point if φ > 0, our N point if φ ≤ 0):

* F has latitude φ − 90° (φ > 0) or φ + 90° (φ ≤ 0) and the same ARMC.
* F's meridian is ours, F's horizon is our prime vertical, and F's prime vertical is our horizon.
* F's north/south points are our zenith/nadir.

For |φ| < ε, F lies inside *its own* polar circle. F then inherits the polar-circle Asc/MC convention used
by every quadrant system (Asc and MC taken 180° round when the raw Asc lies in the half-ecliptic preceding
the MC). That is why the branch structure changes exactly in the tropical band.

**OLD black-box behaviour.** Over 720 ARMCs × 20 latitudes, OLD's `H(ARMC, φ)` equals OLD's own
`C(ARMC, φ ∓ 90°)` in every case, positions **and speeds**: 0.000000" and 0.000000 °/day. In the cases
where F's polar flip triggers, it is shifted by 6 houses (+180°) so that cusp 10 stays the MC.

| lat | C(F) unshifted | rot6 C(F) (F flipped) |
|---|---|---|
| ±60, ±30, ±23.5 | 720 | 0 |
| ±23.0 | 673 | 47 |
| ±10 | 456 | 264 |
| ±0.01 | 360 | 360 |

**Equator convention.** OLD resolves φ = 0 (and −0.0) as the *southern* limit φ → 0⁻. Its H cusps at 0
are identical to those at φ = −1e-9 for all ARMCs tested. For `'H'` only, `ascmc[6]` (the co-ascendant
evaluated at co-latitude 90° − φ) is the southern limit 0°. Every other system keeps the plain
formula's value (180°) at φ = 0.

**Classification.** (b) CONVENTION: OLD is the de facto standard, and its behaviour is the geometric
identity above plus the standard polar convention applied to F. The previous NEW branch rule
(step E→N iff φ ≥ δ_MC) was a self-invented rule that only coincided with OLD for |φ| ≥ ε.

**Fix (`houses.rs`).**
* `solve_horizontal` now evaluates the Campanus construction for F, including F's polar flip, and
  re-anchors by 180° when F flips. Dual-number speeds come out of the same construction.
* `compute_armc_houses`: for `'H'` with φ == 0 the whole evaluation uses φ = −1e-15 rad
  (`HOR_EQUATOR_SOUTH_NUDGE_RAD`, 6e-14°, i.e. the φ → 0⁻ limit).
* Performance: one Campanus evaluation (4 great-circle intersections plus 8 antipodes) replaces 12
  intersections.

**Evidence after fix.** Same 32-latitude × 360-ARMC sweep: 0.0000" and 0.0000 °/day at every latitude.
The exceptions are lat = 0 (0.027", which is F at its pole: exactly the same 0.027" pole-clamp residual
as plain Campanus at ±90°) and ±90 (0.009"). All 16 harness failures are gone.

## Class AUX-EQ — Vertex/co-ascendant for tiny |φ| (outside the grid)

**Cause, (a) BUG in NEW, two layers.**
1. `asc_raw_d` special-cased |cos φ| < 1e-12 and returned π whenever φ ≥ 0. For the auxiliary points
   evaluated at `co_lat = 90° − φ`, a tiny *negative* φ puts the argument just beyond the pole, where the
   correct one-sided limit is 0.
2. Even without that special case, `π/2 − φ` rounds onto `π/2` in f64 for |φ| < ~1e-16 rad. Every
   southern latitude in (−1e-14°, 0) therefore landed on the northern branch.

OLD decides the branch by the sign of φ. For every φ < 0 down to −1e-300 it returns the southern limit
(`ascmc[6]` = 0°). At φ = ±0.0 it returns the northern value (180°) for every system except `'H'`
(southern, class H-EQ). NEW returned 180° for all φ in (−1e-14°, 0].

**Fix.**
* Removed the special case: `tan` of any finite f64 is finite.
* The co-latitude points use `tan(90° − φ) = cot φ` computed directly (`cot_colat`). Its sign follows the
  sign of φ, ±0 maps to the northern branch, and the value is capped at ±1e200 so the Dual derivative
  stays finite. `cot` is also more accurate than `tan(π/2 − φ)` near the poles.

**Evidence after fix.** 20 latitudes (0, −0.0, ±1e-300, ±1e-200, ±1e-100, ±1e-30, ±1e-17, ±1e-16,
±1e-15, ±1e-14, ±1e-9) × 72 ARMCs × 24 systems × all 8 `ascmc` entries plus 12 cusps: 110,592 `ascmc`
comparisons with a worst difference of 0.000001". Before the fix, all `ascmc[6]` values for φ ∈
[−1e-15°, −1e-300] were 180° off.

## Class B-POLE — Alcabitius `'B'` at exactly ±90° (31 harness failures)

**Symptom.** Position differences of 2"–847" and speed differences up to 44 °/day, only at |lat| = 90.

**OLD black-box behaviour.** OLD clamps |lat| internally to 90 − 1e-10°: its outputs at 90 − 1e-10,
90 − 1e-12 and exactly 90 are bit-identical. Its Alcabitius formulation loses accuracy close to the pole.
Max |OLD(lat) − NEW(pole)| for the harness case jd 2447996.64, lon −74.006:

| 90 − lat | 1e-3 | 1e-4 | 1e-5 | 1e-6 | 1e-7 | 1e-8 | 1e-9 | 1e-10 (= OLD's pole) |
|---|---|---|---|---|---|---|---|---|
| N pole | 9.03" | 0.895" | 0.081" | 0.021" | 0.27" | 0.88" | 18.9" | **315.9"** |
| S pole | 9.03" | 0.895" | 0.081" | 0.048" | 0.33" | 10.4" | 41.8" | **479.7"** |

* Down to 1e-5 the sequence converges linearly (×0.1 per decade) onto NEW's pole value, as the exact
  function must.
* From 1e-6 on, the error *grows* roughly as 1/(90 − |φ|). That is the signature of catastrophic
  cancellation (a quantity O(90 − φ) multiplied by tan φ = O(1/(90 − φ))), not of geometry.
* A dense ARMC sweep at ±90 gives OLD errors up to 60,375" (16.8°) and 262 °/day in speed. Speeds show the
  same pattern: at 90 − 1e-4, OLD's and NEW's speeds agree to 1e-4 °/day.
* In the harness cases OLD(+90) ≠ OLD(−90) (e.g. 315.9" vs 479.7") although the limits agree, and the
  `nonut` flag (about 15" of ARMC change) moves OLD's pole value by hundreds of arcseconds.

**NEW.** The RA of the Asc comes from `atan2(sin λ cos ε, cos λ)`, with no tan·tan product, so it is
well conditioned for every φ. It is evaluated at 90 − 1e-6°, within 0.01" of the true limit (linear
convergence above), and its speeds are analytic (Dual numbers).

**Classification.** (c) OLD is ill-conditioned at the singular point. NEW is demonstrably the limit value.

**Harness change (only this case).** For `'B'` with |lat| == 90, OLD is evaluated at ±(90 − 1e-6)°, the
same latitude NEW uses internally, where OLD is still well conditioned. Tolerances stay unchanged
(1" / 1 °/day). Residual: ≤ 0.05" (OLD's own rounding at 1e-6). A tolerance bump was rejected because
OLD's error at its clamp is unbounded in practice (up to 16.8°), so no finite tolerance would be
meaningful. The failure label carries `(OLD@±89.999999)` so the exception is visible in output.

## Class U-POLE / U-EXACT — Krusinski-Pisa-Goelzer `'U'` at exactly ±90° (32 harness failures)

**Symptom.** 2"–7" differences in cusps 4/10 at |lat| = 90 only.

**Geometry.** Cusp 10 is the projection, along its hour circle, of the point 90° from the Asc on the
Asc–zenith great circle. That point is the zenith, whose RA is the ARMC for every |φ| < 90°, so
**cusp 10 ≡ MC and cusp 4 ≡ IC by construction**.

**OLD black-box behaviour.** OLD's cusp 10 minus *OLD's own* `ascmc[1]` (MC), jd 2447996.64 N pole:

| 90 − lat | 1e-5 | 1e-6 | 1e-7 | 1e-8 | 1e-9 | 1e-10 (= OLD's pole) |
|---|---|---|---|---|---|---|
| OLD cusp10 − OLD MC | −0.0001" | −0.0006" | −0.0058" | −0.058" | −0.58" | **−5.79"** |

The deviation grows exactly as 1/(90 − |φ|), from computing the zenith's RA out of components of size
cos φ. Over 720 ARMCs at ±90, max |cusp10 − MC| is OLD 7.317" and NEW 2e-10".

**Classification.** (c) OLD floating-point artifact. NEW was already correct to 0.002". It is now exact,
which counts as a small (a) improvement.

**Fix (`houses.rs`).** `solve_krusinski` assigns cusps 1/4/7/10 = Asc/IC/Dsc/MC exactly. Division points
u and u − 180° are antipodal, so only 4 projections are computed, down from 12 (a 3× reduction in trig).
OLD parity at every non-pole latitude is unchanged (0.0000").

**Harness change.** Same reference-latitude exception as B-POLE (`'U'`, |lat| == 90 only, tolerances
unchanged). Residual ≤ 0.0015".

## Class ARMC-RATE — ARMC speed and every cusp speed biased by about 6e-8 relative (outside the grid)

**Cause, (a) BUG in NEW.** `swe_houses_ex2` differentiated ARMC and ε by central difference over ±1 min
but divided by the nominal `2h`. Near JD 2.4e6 the f64 ulp is 4.66e-10 d, so `t ± h` round, and the
actual step `(t + h) − (t − h)` (exact by Sterbenz) differs from 2h by up to ~1e-7 relative. NEW
reported an ARMC rate of 360.9856258 °/day (nonut). The ayanamsa-rate difference had the same flaw.

**Evidence.** An exact-step numerical derivative of *both* libraries' ARMC positions gives
360.98564736 °/day in nonut mode, which is the IAU GMST rate (360 × 1.002737909350795). OLD instead
reports a fixed constant 360.985647335 °/day as `ascmc_speed[2]` at every date and flag, ignoring the
nutation rate (true rate in trop mode, e.g. 2026-06-21: 360.98563057).

**Fix.** Divide by the actual step (ARMC, ε and ayanamsa rates). NEW now reports the true derivative.
The residual vs OLD is ≤ ~4e-5 °/day in the ARMC rate (≤ 1e-7 relative in cusp speeds) and comes from
OLD's constant. That is (c): NEW is the exact time derivative of its positions, independently confirmed
by exact-step differentiation of OLD's own ARMC.

## Class G-SID — Gauquelin `'G'` polar fallback in sidereal mode (outside the grid; `'G'` not in the harness list)

**Cause, (a) BUG in NEW.** On the Porphyry fallback (polar circle, rc = −1) only cusps 1..=12 are
meaningful and slots 13..=36 are zero. The 36-slot output loop still applied the sidereal correction to
every slot, so NEW returned `(0 − ayanamsa) mod 360` (e.g. 335.77°) in slots 13..=36, where OLD returns 0.

**Fix.** Track the number of valid sectors (`g_valid` = 36, or 12 on fallback) and write plain zeros
(position and speed) for the rest.

**Evidence.** `swe_houses_ex2` sweep, sidereal: 311/595 → 3/595 bad cases. The remaining 3 are the 2100-date
ARMC residual at ±66.56°, 0.34" (see Residuals).

## Class SUN-A9 — Sunshine `'I'`/`'i'`: `ascmc[9]` (outside the harness, which compares `ascmc[0..8]`)

**OLD black-box behaviour.**
* `swe_houses_ex2` with `'I'`/`'i'` returns the Sun's apparent declination in `ascmc[9]` in **degrees,
  even with `SEFLG_RADIANS`**, with `ascmc_speed[9]` = 0. Every other system returns 0 there.
* `swe_houses_armc_ex2` reads the Sun's declination from `ascmc[9]` for `'I'`/`'i'` and hands the input
  back unchanged (e.g. 12.3 → 12.3). Other systems clear the slot.

NEW cleared `ascmc[9]` in both functions, destroying the caller's input in the ARMC variant.

**Classification.** (b) convention: an API contract that round-trips the declination between the two
functions. **Fix.** Both entry points now follow it; the ARMC variant writes back the caller's exact input.

## Residuals with no code change

* **W (whole sign) at exactly ±90° (outside the harness dates).** At the pole the Asc is the equinox,
  exactly on a sign boundary, so the whole-sign house is decided by the sign of a vanishing offset δ.
  NEW follows the φ → ±90 limit (sign of δ). OLD, at its 90 − 1e-10 clamp, rounds the Asc to exactly
  180.0/0.0 over some ARMC ranges (e.g. +90°: ARMC ≈ 75–105° and 255–285°; asymmetric between the
  poles) and then picks the later sign. Result: 47/360 ARMCs differ by 30° in a sweep, and none of the
  harness cases. Classification (c): a rounding artifact at a mathematically undefined point, not
  replicable without copying OLD's floating-point evaluation order.
* **Koch at −66.56°, 2026-06-21, lon 0 (outside the grid).** The 1.24 °/day speed difference is on
  cusp 2, which moves at 374,685 °/day (relative 3.4e-6). This is the singular configuration with the MC
  at the solstice exactly on the polar circle; the 1-minute numerical derivative there is already
  127,860 °/day. Positions agree to 0.1". No change.
* **Sunshine `'I'` at −66.56°, June solstice (outside the grid).** Up to 5.2"/10.8" (cusp 8). The cause is
  a 0.38 mas difference in the Sun's apparent declination between the two ephemerides (OLD
  23.437851125°, NEW 23.437851020°) amplified by ∂cusp8/∂δ☉ = −13,600 °/° (13.6" per mas) at the
  polar-night boundary. The house formula is identical: each library reproduces its own `ex2` output
  from its own declination through `swe_houses_armc_ex2(ascmc[9] = δ☉)` to ≤ 0.0001". Both use the
  apparent declination even with `SEFLG_NONUT`. Out of scope (planetary ephemeris).
* **Sunshine `'I'` cusp speeds (shared simplification).** Both libraries treat δ☉ as constant when
  differentiating, and report *identical* speeds. For example, 2026-03-21 at 51.5°N, cusp 2 is reported
  at 653.050 vs a true derivative of 652.892 °/day. NEW keeps OLD's behaviour for parity. Passing
  `xx[4]` (dδ☉/dt) into the Dual in `sun_declination_dual` would make the speeds exact. This is
  recommended as a follow-up decision, because it would deliberately diverge from the reference.
* **Sunshine `'I'` at the grazing-Sun boundary (outside the grid).** Let x = tan φ · tan δ☉. OLD returns
  rc = −1 (Porphyry) only for **northern** latitudes with x ∈ [1, 1 + ~1e-7), a band about 0.01" of
  latitude wide. For x > 1 + 1e-7 and for all southern latitudes it clamps the semi-arc exactly like NEW
  (rc = 0, identical cusps). The band is one-sided and hemisphere-asymmetric, so it is a floating-point
  artifact of OLD's evaluation, not a definition. NEW's clamped construction is continuous across x = 1.
  Classification (c), not replicated; no harness case comes near it (closest is x = 1.0004).
  Everywhere else `'I'` matches: ARMC sweep over 16 latitudes × 7 declinations × 120 ARMCs gives 0.0".
* **Sunshine-Makransky `'i'` (open item; `'i'` is not in the harness list).**
  * The fallback rule matches: rc = −1 iff the Sun is circumpolar/never rises (|x| ≥ 1, agreement down
    to |x| − 1 = 1e-13).
  * OLD's `'i'` cusps differ from OLD's own `'I'` (and so from NEW, which shares the Treindl
    construction) for the two cusps adjacent to the horizon in the *longer* semi-arc: cusps 2/6 when the
    Sun's night is long, 8/12 when its day is long. This happens at high latitudes / extreme declinations,
    e.g. 100% of ARMCs at ±60° with δ☉ = ±23.4°, and at ±70° with δ☉ = ±15°. The OLD values lie on
    different great circles, not on the antipodal intersection.
  * In sidereal mode OLD's `'i'` sometimes clamps instead of falling back, and then flips the MC by 180°
    relative to tropical mode, at identical geometry.

  Reproducing this needs Makransky's own published construction. It is left unchanged (NEW = Treindl
  construction with the matching fallback rule) and flagged for a dedicated follow-up.
* **Dates 1600/2100 (outside the harness dates).** Small differences (≤ 0.09" at mid latitudes, ≤ 0.6" at
  polar latitudes). ARMC itself differs by 0.037" at 2100 (0.002" elsewhere), which is a ΔT/sidereal-time
  model difference in `time.rs`, outside houses.

## Harness changes (`parity_bench/edge_case_parity.rs`)

1. Line ~727 (suite 2): `(flg & SEFLG_TOPOCTR)` → `(iflag & SEFLG_TOPOCTR)`. The original did not compile.
2. `SuiteReport::check`: env `PARABOLA_FAIL_PRINT_LIMIT` overrides the printed-failure cap (default 20).
3. `run_suite_1_houses`: the B/U exact-pole reference-latitude exception documented above.

## Performance

No allocations were added; every change is stack-only arithmetic.

`swe_houses_armc_ex2`, 200k calls, mean of two runs, baseline → new (machine shared with other jobs,
about ±10% noise):

| System | baseline | new |
|---|---|---|
| H | ~1.29 µs | 0.76 µs |
| U | ~1.42 µs | 0.72 µs |
| B | ~0.9 µs | 0.62 µs |
| P, K, C, R, E, W | — | equal or slightly faster |

`swe_houses_ex2` is about 11 µs/call either way. It is dominated by the three sidereal-time/frame
evaluations used for the ARMC and obliquity rates. Replacing the finite difference with an analytic rate
in `time.rs` would be a worthwhile follow-up, outside this scope.

## Tests

`cargo test --release --no-fail-fast` (with `PARABOLA_EPHE_BLOB_PATH` pointing at the main checkout's
`ephe/`, because the worktree lacks the git-ignored blobs) gives results identical to a pristine-HEAD
baseline:

* lib: 36 passed, 2 failed. Both failures are pre-existing and unrelated to houses:
  `engine::tests::test_ecl_nut_and_chiron_no_fidat_desync` and
  `sidereal::tests::regression::rayon_parallel_calls_never_leak_swed_tls_state`.
* Integration: 3 passed.

## Clean-room compliance

No Swiss Ephemeris source, header or binary internals were opened, read, grepped or disassembled at any
point. Nothing under `/home/lr1029/dev/parabola_ui_flutter/core_rust_rewrite/` was read, and no `swe*.c/.h`
anywhere. `libold_laminar.so` was only `dlopen`ed and called through its public C functions. Its
ephemeris path argument is the harness default, passed as an opaque string. All conventions were derived
from black-box input/output behaviour and from published house-system definitions and spherical geometry.
