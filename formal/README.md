# PARABOLA formal verification (Lean 4)

Machine-checked proofs about the mathematics of PARABOLA's astronomical core,
`core_rust_rewrite/LaminarOne` (Laminar One). Every theorem is checked by the Lean 4 kernel, so
anyone can re-verify the results on their own machine without trusting us.

> **Status (work in progress):** `Lattice` and `Calendar` are complete and kernel-checked (core
> Lean only, no `sorry`). The Mathlib-based modules (`DeltaT` … `Blend`) are drafted and await
> their first build against the pinned Mathlib; `scripts/verify.sh` and the release-readiness
> check refuse to pass while any `sorry` remains.

## Checking the proofs yourself

1. Install [elan](https://github.com/leanprover/elan), the Lean toolchain manager.
2. From the repository root:

   ```sh
   ./formal/scripts/verify.sh
   ```

The Lean version is pinned in [`lean-toolchain`](lean-toolchain) and the Mathlib release in
[`lakefile.toml`](lakefile.toml) / [`lake-manifest.json`](lake-manifest.json); elan and Lake fetch
both automatically. `verify.sh` then

1. checks that the constants and tables modelled in Lean are identical to the ones in the Rust
   source (`scripts/check_data_sync.py`), so the proofs cannot drift away from the code;
2. downloads Mathlib's prebuilt cache and builds the whole library, failing on any `sorry`;
3. prints the axioms used by every headline theorem (`Audit.lean`) and fails unless they are only
   Lean's standard `propext`, `Classical.choice` and `Quot.sound`. No `native_decide` is used; all
   computation is checked by the kernel.

The same script runs in CI (`.github/workflows/ci.yml`, job `formal-proofs`).

## What is proven

Each Lean file names the Rust functions it models; the Lean definitions transcribe the Rust
expressions (same constants, same operation structure). Statements quantify over **all** inputs
unless a hypothesis says otherwise.

| Lean module | Rust source | Main results |
| :--- | :--- | :--- |
| `Lattice` | `geom.rs` | `CIRCLE_TICKS = 2¹⁰·3⁶·5⁶·7·11`; every `TICKS_PER_*` constant is an exact quotient; for every tick value the sign/°/′/″ decomposition is in range, is the floor to the arcsecond, and recomposes the input; the nakshatra/pada guards never fire; the divisional-chart (varga) path is an exact linear stretch with no `u128` overflow. |
| `Calendar` | `time.rs` `julday`, `revjul` | `revjul (julday d) = d` for every valid date and `julday (revjul z) = z` with a valid date for every day number, in both proleptic calendars and for all years; agreement with Meeus' reference table; every `f64` floor in `revjul` is at a provable distance from an integer, so IEEE rounding cannot change it. |
| `DeltaT` | `time.rs`, `time_tables.rs` | The SMH (2016) spline table joins continuously in value and slope to its 3-decimal rounding, and the long-term parabola meets it exactly; the Espenak & Meeus (2006) pieces join within 0.3 s at every boundary. |
| `SiderealTime` | `time.rs` | The split-precision Earth Rotation Angle equals the IAU formula modulo whole turns for every date; the IAU 1982 GMST constants are mutually consistent and the 0h-epoch form is continuous at midnight. |
| `Rotation` | `frames.rs` | `rot_x/y/z` are proper rotations and compose additively; frame bias, every precession model (IAU 1976/2000/2006 Euler angles, Laskar, Vondrák pole construction), nutation and their products are proper rotations for all model angles. |
| `Spherical` | `frames.rs`, `houses.rs` | `cart_to_sph_rad` inverts to the original vector; ecliptic ↔ equatorial and `swe_azalt` ↔ `swe_azalt_rev` are mutually inverse. |
| `Houses` | `houses.rs` | The ascendant formula always lies on the horizon and, outside the polar circles, on its eastern half (why the polar-circle flip exists); the MC lies on the upper meridian with right ascension = ARMC; Regiomontanus, Campanus, Horizontal, APC and Sunshine cusps lie on their defining great circles; the Placidus/Koch semi-arc (`asin`) and the APC/Sunshine semi-arc (`acos`) agree and end on the horizon; the horizon-dip formula equals the geometric dip. |
| `Chebyshev` | `simd_cheb.rs`, `moseph.rs` | Clenshaw's recurrence equals `Σ cₖ Tₖ(x)`; the velocity recurrence is its exact derivative (with the segment chain-rule factor); the forward recurrence of the analytical ephemeris computes the same series; `Tₙ(cos θ) = cos nθ`. |
| `Dual` | `houses.rs` `Dual` | Each forward-mode dual-number operation implements its differentiation rule, so cusp and angle speeds are exact time derivatives; the implicit-differentiation speed of Placidus/Gauquelin cusps is correct. |
| `Aberration` | `astrometry.rs` | The relativistic aberration formula maps unit vectors to unit vectors and is inverted by the opposite velocity; the light-deflection correction is orthogonal to the direction. |
| `Equinoctial` | `moseph.rs` | The generalised Kepler equation has exactly one solution (Newton denominator never vanishes); the orbital-plane basis is orthonormal; the in-plane coordinates give the orbital radius. |
| `Blend` | `moseph.rs`, `time.rs` | The quintic smoothstep blend of epoch zones matches both zones to second order at the window ends (C² ephemeris); the ΔT cross-fade is C¹. |

## Findings

Writing these proofs found three defects in the core. All are fixed and covered by Rust
regression tests in `time.rs`:

1. **IAU 1982 GMST** (`gmst_iau1982_rad`, used with `SEMOD_SIDT_IAU_1976`) evaluated the 0h-UT
   polynomial at the current instant *and* added the time of day at the sidereal rate, counting
   the daily excess twice: GMST was too large by `236.555 s × (UT/24h)`, up to ~1° of ARMC.
2. **Espenak & Meeus (2006) ΔT**: the 1941–1961 and 1961–1986 pieces used `t²/233, t³/2547`
   (resp. `t²/260, t³/718`) as `t³, t⁴` coefficients. ΔT jumped by +6.3 s, −46.0 s and +23.2 s at
   the piece boundaries and was wrong by up to ~46 s for 1941–1986 under that model (also used by
   the Stephenson–Morrison and Borkowski selections for −500…2050).
3. **IERS 2010 fundamental argument `L_E`** (Eq. 5.44) was transcribed as `1.753470369`
   instead of `1.753470314` rad in the IAU 2000A nutation and the equation-of-the-equinoxes
   complementary terms (a 5.5 × 10⁻⁸ rad phase error; numerically negligible).

## Trusted base and scope

* **Trusted:** the Lean 4 kernel, Mathlib's definitions of the real numbers and elementary
  functions, and that each Lean definition is a faithful transcription of the cited Rust code
  (reviewable side by side; constants and tables are checked mechanically by
  `check_data_sync.py`).
* **Exact vs floating point:** the proofs are about exact real (or integer) arithmetic. For the
  integer algorithms (`Lattice`, `Calendar`) this is the Rust arithmetic itself, with overflow
  ruled out. For the floating-point code they establish that the *formulas* are right;
  rounding error is not modelled, except where it decides a discrete result (the `revjul` floors).
* **Not covered here:** the accuracy of empirical models and data (DE441 states, nutation series
  coefficients, fitted analytical series, refraction laws, ΔT observations). That is what the
  black-box parity suite (`parity_bench/`) and the JPL Horizons comparisons check.
