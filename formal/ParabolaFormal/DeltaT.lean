/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import Mathlib

/-!
# ΔT model data (`time.rs`, `time_tables.rs`)

Exact rational checks of the ΔT model **data as transcribed in the code**.  A transcription error
in a coefficient shows up as a discontinuity between consecutive pieces, so these theorems are a
mechanical audit of the tables against their published continuity.

* Stephenson, Morrison & Hohenkerk (2016), Table S15 (`SMH2016_SPLINE`, `smh2016` below, copied
  verbatim; `formal/scripts/check_data_sync.py` keeps the copy identical to the Rust table):
  consecutive segments share their knots (`smh_knots_chain`), join in value to `0.001 s`
  (`smh_value_continuous`) and in slope to `0.001 s/yr` (`smh_slope_continuous`) — the rounding of
  the published 3-decimal coefficients; the long-term parabola `−499.7337208 + 32.5 u²` meets the
  spline at −720 to within 0.005 s (`smh_longterm_join`) and the future wing starts exactly at the 2016
  endpoint value (`smh_future_join`).  Its slope does **not** match there
  (`smh_future_slope_jump`: `0.3067` vs `0.1227 s/yr`), so ΔT is only C⁰ at 2016 when the observed
  IERS/USNO tables are unavailable.
* Espenak & Meeus (2006), NASA polynomial expressions (`eval_espenak_meeus_2006`): every pair of
  adjacent pieces joins within `0.3 s` (`em_continuous`), the inherent fit residual of the
  published polynomials.  The former 1941–1961 / 1961–1986 pieces violated this by
  `+6.3 s` / `−46.0 s` / `+23.2 s` (`em_old_pieces_discontinuous`); they are fixed in `time.rs`.
-/

namespace ParabolaFormal.DeltaT

/-- `SMH2016_SPLINE`: `(k_i, k_(i+1), a0, a1, a2, a3)`, `t = (year − k_i)/(k_(i+1) − k_i)`. -/
def smh2016 : List (ℚ × ℚ × ℚ × ℚ × ℚ × ℚ) := [
    ((-720), 400, 20550.593, (-21268.478), 11863.418, (-4541.129)),
    (400, 1000, 6604.404, (-5981.266), (-505.093), 1349.609),
    (1000, 1500, 1467.654, (-2452.187), 2460.927, (-1183.759)),
    (1500, 1600, 292.635, (-216.322), (-43.614), 56.681),
    (1600, 1650, 89.38, (-66.754), 31.607, (-10.497)),
    (1650, 1720, 43.736, (-49.043), 0.227, 15.811),
    (1720, 1800, 10.73, (-1.321), 62.25, (-52.946)),
    (1800, 1810, 18.714, (-4.457), (-1.509), 2.507),
    (1810, 1820, 15.255, 0.046, 6.012, (-4.634)),
    (1820, 1830, 16.679, (-1.831), (-7.889), 3.799),
    (1830, 1840, 10.758, (-6.211), 3.509, (-0.388)),
    (1840, 1850, 7.668, (-0.357), 2.345, (-0.338)),
    (1850, 1855, 9.317, 1.659, 0.332, (-0.932)),
    (1855, 1860, 10.376, (-0.472), (-2.463), 1.596),
    (1860, 1865, 9.038, (-0.61), 2.325, (-2.497)),
    (1865, 1870, 8.256, (-3.45), (-5.166), 2.729),
    (1870, 1875, 2.369, (-5.596), 3.02, (-0.919)),
    (1875, 1880, (-1.126), (-2.312), 0.264, (-0.037)),
    (1880, 1885, (-3.211), (-1.894), 0.154, 0.562),
    (1885, 1890, (-4.388), 0.101, 1.841, (-1.438)),
    (1890, 1895, (-3.884), (-0.531), (-2.473), 1.87),
    (1895, 1900, (-5.017), 0.134, 3.138, (-0.232)),
    (1900, 1905, (-1.977), 5.715, 2.443, (-1.257)),
    (1905, 1910, 4.923, 6.828, (-1.329), 0.72),
    (1910, 1915, 11.142, 6.33, 0.831, (-0.825)),
    (1915, 1920, 17.479, 5.518, (-1.643), 0.262),
    (1920, 1925, 21.617, 3.02, (-0.856), 0.008),
    (1925, 1930, 23.789, 1.333, (-0.831), 0.127),
    (1930, 1935, 24.418, 0.052, (-0.449), 0.142),
    (1935, 1940, 24.164, (-0.419), (-0.022), 0.702),
    (1940, 1945, 24.426, 1.645, 2.086, (-1.106)),
    (1945, 1950, 27.05, 2.499, (-1.232), 0.614),
    (1950, 1953, 28.932, 1.127, 0.22, (-0.277)),
    (1953, 1956, 30.002, 0.737, (-0.61), 0.631),
    (1956, 1959, 30.76, 1.409, 1.282, (-0.799)),
    (1959, 1962, 32.652, 1.577, (-1.115), 0.507),
    (1962, 1965, 33.621, 0.868, 0.406, 0.199),
    (1965, 1968, 35.093, 2.275, 1.002, (-0.414)),
    (1968, 1971, 37.956, 3.035, (-0.242), 0.202),
    (1971, 1974, 40.951, 3.157, 0.364, (-0.229)),
    (1974, 1977, 44.244, 3.198, (-0.323), 0.172),
    (1977, 1980, 47.291, 3.069, 0.193, (-0.192)),
    (1980, 1983, 50.361, 2.878, (-0.384), 0.081),
    (1983, 1986, 52.936, 2.354, (-0.14), (-0.166)),
    (1986, 1989, 54.984, 1.577, (-0.637), 0.448),
    (1989, 1992, 56.373, 1.649, 0.709, (-0.277)),
    (1992, 1995, 58.453, 2.235, (-0.122), 0.111),
    (1995, 1998, 60.677, 2.324, 0.212, (-0.315)),
    (1998, 2001, 62.899, 1.804, (-0.732), 0.112),
    (2001, 2004, 64.082, 0.675, (-0.396), 0.193),
    (2004, 2007, 64.555, 0.463, 0.184, (-0.008)),
    (2007, 2010, 65.194, 0.809, 0.161, (-0.101)),
    (2010, 2013, 66.063, 0.828, (-0.142), 0.168),
    (2013, 2016, 66.917, 1.046, 0.36, (-0.282)) ]

def knot0 (r : ℚ × ℚ × ℚ × ℚ × ℚ × ℚ) : ℚ := r.1
def knot1 (r : ℚ × ℚ × ℚ × ℚ × ℚ × ℚ) : ℚ := r.2.1
/-- Segment value at its end (`t = 1`). -/
def endValue (r : ℚ × ℚ × ℚ × ℚ × ℚ × ℚ) : ℚ := r.2.2.1 + r.2.2.2.1 + r.2.2.2.2.1 + r.2.2.2.2.2
/-- Segment slope (s/yr) at its end and at its start. -/
def endSlope (r : ℚ × ℚ × ℚ × ℚ × ℚ × ℚ) : ℚ :=
  (r.2.2.2.1 + 2 * r.2.2.2.2.1 + 3 * r.2.2.2.2.2) / (r.2.1 - r.1)
def startSlope (r : ℚ × ℚ × ℚ × ℚ × ℚ × ℚ) : ℚ := r.2.2.2.1 / (r.2.1 - r.1)

theorem smh_length : smh2016.length = 54 := by decide

theorem smh_knots_chain : ∀ p ∈ smh2016.zip smh2016.tail, knot1 p.1 = knot0 p.2 := by
  decide +kernel

theorem smh_value_continuous :
    ∀ p ∈ smh2016.zip smh2016.tail,
      -1/1000 ≤ endValue p.1 - p.2.2.2.1 ∧ endValue p.1 - p.2.2.2.1 ≤ 1/1000 := by
  decide +kernel

theorem smh_slope_continuous :
    ∀ p ∈ smh2016.zip smh2016.tail,
      -1/1000 ≤ endSlope p.1 - startSlope p.2 ∧ endSlope p.1 - startSlope p.2 ≤ 1/1000 := by
  decide +kernel

/-- The long-term parabola (`year < −720`) with the constant of `time.rs`, `−499.7337208`, meets the
first spline segment (`20550.593 s`) to within `0.005 s`.  (The exactly continuous constant would
be `−499.73825`; the code keeps the reference implementation's value, a 0.0045 s difference that
is negligible against the deep-time uncertainty of ΔT.) -/
theorem smh_longterm_join :
    |((-499.7337208 : ℚ) + 32.5 * ((-720 - 1825) / 100) ^ 2) - 20550.593| < 5 / 1000 := by
  norm_num [abs_lt]

/-- The future wing `p_near = 68.041 + 0.1227 Δ + 0.00295 Δ²` starts at the 2016 endpoint value. -/
theorem smh_future_join : endValue (2013, 2016, 66.917, 1.046, 0.36, -0.282) = 68.041 ∧
    smh2016.getLast? = some (2013, 2016, 66.917, 1.046, 0.36, -0.282) := by
  constructor
  · norm_num [endValue]
  · rfl

/-- …but not with the endpoint slope: the spline ends with `0.92/3 ≈ 0.3067 s/yr`, the future
wing starts with `0.1227 s/yr`. -/
theorem smh_future_slope_jump : endSlope (2013, 2016, 66.917, 1.046, 0.36, -0.282) - 0.1227 =
    0.92 / 3 - 0.1227 := by
  norm_num [endSlope]

/-! ## Espenak & Meeus (2006) -/

/-- The pieces of `eval_espenak_meeus_2006`, indexed in the order of the Rust `if` chain. -/
def em : ℕ → ℚ → ℚ
  | 0, y => let u := (y - 1820) / 100; -20 + 32 * u * u
  | 1, y => let u := y / 100
      10583.6 + u * (-1014.41 + u * (33.78311 + u * (-5.952053 + u * (-0.1798452
        + u * (0.022174192 + u * 0.0090316521)))))
  | 2, y => let u := (y - 1000) / 100
      1574.2 + u * (-556.01 + u * (71.23472 + u * (0.319781 + u * (-0.8503463
        + u * (-0.005050998 + u * 0.0083572073)))))
  | 3, y => let t := y - 1600; 120 - 0.9808 * t - 0.01532 * t * t + t * t * t / 7129
  | 4, y => let t := y - 1700; 8.83 + t * (0.1603 + t * (-0.0059285 + t * (0.00013336 - t / 1174000)))
  | 5, y => let t := y - 1800
      13.72 + t * (-0.332447 + t * (0.0068612 + t * (0.0041116 + t * (-0.00037436
        + t * (0.0000121272 + t * (-0.0000001699 + t * 0.000000000875))))))
  | 6, y => let t := y - 1860
      7.62 + t * (0.5737 + t * (-0.251754 + t * (0.01680668 + t * (-0.0004473624 + t / 233174))))
  | 7, y => let t := y - 1900; -2.79 + t * (1.494119 + t * (-0.0598939 + t * (0.0061966 - t * 0.000197)))
  | 8, y => let t := y - 1920; 21.20 + t * (0.84493 + t * (-0.076100 + t * 0.0020936))
  | 9, y => let t := y - 1950; 29.07 + t * (0.407 - t / 233 + t * t / 2547)
  | 10, y => let t := y - 1975; 45.45 + t * (1.067 - t / 260 - t * t / 718)
  | 11, y => let t := y - 2000
      63.86 + t * (0.3345 + t * (-0.060374 + t * (0.0017275 + t * (0.000651814 + t * 0.00002373599))))
  | 12, y => let t := y - 2000; 62.92 + 0.32217 * t + 0.005589 * t * t
  | 13, y => -20 + 32 * ((y - 1820) / 100) ^ 2 - 0.5628 * (2150 - y)
  | _, y => let u := (y - 1820) / 100; -20 + 32 * u * u

/-- The boundary between piece `i` and piece `i + 1`. -/
def emBound : List ℚ := [-500, 500, 1600, 1700, 1800, 1860, 1900, 1920, 1941, 1961, 1986, 2005,
  2050, 2150]

theorem em_continuous :
    ∀ i < 14, -3/10 < em (i + 1) (emBound.getD i 0) - em i (emBound.getD i 0) ∧
      em (i + 1) (emBound.getD i 0) - em i (emBound.getD i 0) < 3/10 := by
  decide +kernel

/-- The pieces as they were written before the fix (`t * (0.407 − t·t/233 + t·t·t/2547)` and
`t * (1.067 − t·t/260 − t·t·t/718)`). -/
def emOld9 (y : ℚ) : ℚ := let t := y - 1950; 29.07 + t * (0.407 - t * t / 233 + t * t * t / 2547)
def emOld10 (y : ℚ) : ℚ := let t := y - 1975; 45.45 + t * (1.067 - t * t / 260 - t * t * t / 718)

theorem em_old_pieces_discontinuous :
    6 < emOld9 1941 - em 8 1941 ∧ emOld10 1961 - emOld9 1961 < -46 ∧
      23 < em 11 1986 - emOld10 1986 := by
  norm_num [emOld9, emOld10, em]

end ParabolaFormal.DeltaT
