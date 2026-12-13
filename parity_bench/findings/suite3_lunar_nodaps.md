# Suite 3 — Lunar Points & `swe_nod_aps_ut`: parity findings

Status: work in progress (updated per commit).

Clean-room statement: every conclusion below comes from (a) black-box calls into the OLD
library through the parity harness / a dlopen probe, (b) NEW's own clean-room code and the
DE441 data it ships, (c) published literature and the *prose* of the published Swiss
Ephemeris general documentation. No Swiss Ephemeris source or binary internals were read.

Baseline (harness typo fixed, before any core change): Suite 3 = 286/648 passed, 362 failed.

## 1. Mean node (10) and mean apogee (12): ~0.12" offset — FIXED (convention)

Root cause: **lunar-theory polynomial, not frames/nutation/ΔT.**

Isolation (probe, swe_calc = TT input):

| test | NEW − OLD |
|---|---|
| J2000.0, NONUT | 0.0001" |
| 2026-01-01 TT, NONUT | +0.1234" |
| 2026-01-01 TT, with nutation | +0.1234" (Δψ identical to 1e-12°) |
| 2026, J2000 frame | +0.1234" |
| 2026, calc_ut | +0.1229" (ΔT contributes only 0.0005") |

The difference is zero at J2000 and grows linearly (0.4706"/cy, plus small T², T³ terms)
for both the node and the perigee ⇒ a secular-rate difference in the mean-element polynomial.
NEW used ELP2000-82B inertial rates + IAU-1976 precession (5029.0966"/cy).
Published SE documentation states its mean node/apogee come from "Moshier's lunar routine"
(ELP2000-85 adjusted to a JPL ephemeris over 3000 BCE–3000 CE) plus DE431-derived corrections
outside that range.

Black-box least squares of OLD's output (1 AD .. 2890 AD, 580 epochs) fits a pure quartic with
max residual 3e-7" (node) and 4e-7" (perigee); the constant terms are exactly the published
ELP2000-82B/85 values 125°02'40.39816" and 83°21'11.67475". Inclination 5.1453964°, a=384400 km,
e=0.054900489 were already identical. NEW now uses these measured polynomials
(`mean_lunar_node_deg`, `mean_lunar_perigee_deg`, shared by `swe_calc*` and `swe_nod_aps*`).
Result: |NEW − OLD| < 1e-6" (TT), 0.0005" in UT mode (ΔT difference of 0.21 s, owned by the
time-code expert).

Not shared with Chiron/Ceres: the planets go through the frames code, the mean lunar points do
not. The Chiron/Ceres ~0.12" is coincidentally similar in size; it is *not* explained by this.

Known remaining difference (not tested by the harness): outside ≈1 AD .. 2890 AD OLD adds a
DE431-derived correction table (documented) — measured jumps start at T≈+8.9 cy and T≈−20 cy,
reaching ~1.3" at 3000 AD and ~60" at 4000 BC. NEW extrapolates the polynomial there.

## 2. True node (11) / osculating apogee (13)

* Light-time convention (b): OLD evaluates the osculating orbit from the geocentric lunar state
  at `t − r_moon/c` (pure time retardation, no aberration) unless `SEFLG_TRUEPOS`;
  measured τ equals r/c of the Moon to 1e-4 s. NOABERR/NOGDEFL do not change it. NEW now does
  the same (previously no retardation ⇒ up to 0.28" for the osc. apogee, 0.008" for the node).
* HELCTR/BARYCTR: OLD returns a zero vector (rc keeps the flags); NEW now matches.
* J2000 frame: NEW zeroed the node latitude in the J2000 frame (wrong; OLD gives e.g. 2.75");
  fixed.
* Speeds: (i) frame-rate terms (precession for J2000, ayanamsha rate for sidereal) were missing
  (≈3.8e-5°/d) — speeds are now differences of output-frame positions; (ii) the finite
  difference divided by the nominal 2·dt although `jd±dt` is rounded to a 4.7e-10 d grid near
  JD 2.46e6, a relative speed bias of up to 2e-6 — now divided by the representable step.
  **The same step-rounding bias exists in the generic planet path (`calc_internal`, dt=2e-4);
  not changed here (shared code) — reported to the coordinator.**

(Further sections — interpolated apsides, nod_aps — in progress.)
