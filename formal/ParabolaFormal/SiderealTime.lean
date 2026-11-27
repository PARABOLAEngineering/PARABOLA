/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import Mathlib

/-!
# Sidereal time (`time.rs`)

* `era_split_exact`: `earth_rotation_angle_rad` evaluates the IAU 2000 ERA
  `θ = 2π (0.7790572732640 + 1.00273781191135448 · D_U)` as
  `0.7790572732640 + d_frac + fract(k · d_int) + k · d_frac` with `d_int = trunc(D_U)` and
  `k = 0.00273781191135448`, to keep nanosecond phase precision over ±15 000 years.  The
  rearrangement is exact modulo whole turns for every `D_U` (Rust's sign-preserving `f64::fract`
  is used, exactly as in the code).
* IAU 1982 GMST (`gmst_iau1982_rad`, Aoki et al. 1982): the cubic is GMST at 0h UT1 and the time
  of day is added at the rate `r = 1.002737909350795`.  `gmst1982_daily_excess` shows that the
  century coefficient and `r` encode the same daily excess (`8640184.812866 / 36525` vs
  `86400 (r − 1)`, equal to `4e-11 s`), which is what makes the 0h-epoch form continuous at every
  midnight (`gmst1982_midnight_continuity`).  The former implementation evaluated the cubic at
  the instant *and* added `r·UT`; `gmst1982_old_defect` is its error, `236.555 s × (UT/day)`
  (up to ~1° of ARMC), now fixed in `time.rs`.
-/

open Real

namespace ParabolaFormal.SiderealTime

/-- Rust `f64::fract`: `x − trunc(x)` (same sign as `x`). -/
noncomputable def rustFract (x : ℝ) : ℝ := x - (if 0 ≤ x then (⌊x⌋ : ℝ) else (⌈x⌉ : ℝ))

theorem rustFract_sub_int (x : ℝ) : ∃ n : ℤ, rustFract x = x - n := by
  unfold rustFract
  by_cases h : 0 ≤ x
  · exact ⟨⌊x⌋, by simp [h]⟩
  · exact ⟨⌈x⌉, by simp [h]⟩

/-- The ERA rearrangement is exact modulo one turn. -/
theorem era_split_exact (dint : ℤ) (dfrac : ℝ) :
    let k : ℝ := 0.00273781191135448
    let turns := 0.7790572732640 + dfrac + rustFract (k * dint) + k * dfrac
    Int.fract turns = Int.fract (0.7790572732640 + (1 + k) * (dint + dfrac)) := by
  intro k turns
  obtain ⟨n, hn⟩ := rustFract_sub_int (k * dint)
  rw [Int.fract_eq_fract]
  refine ⟨-(n + dint), ?_⟩
  simp only [turns, hn]
  push_cast
  ring

/-! ## IAU 1982 GMST -/

/-- The cubic (seconds) of Aoki et al. (1982), `T_u` in Julian centuries. -/
def gmst0 (tu : ℚ) : ℚ := 24110.54841 + 8640184.812866 * tu + 0.093104 * tu ^ 2 - 6.2e-6 * tu ^ 3

def r : ℚ := 1.002737909350795

/-- The century coefficient and the sidereal rate describe the same daily excess
(to `4e-11 s` per day). -/
theorem gmst1982_daily_excess :
    |8640184.812866 / 36525 - 86400 * (r - 1)| < 1e-10 := by
  norm_num [r, abs_lt]

/-- Continuity at midnight of the fixed formula `gmst0(T_u(0h)) + 86400 r · UT_day`: the value at
the end of one day (`UT_day = 1`) and at the start of the next (`UT_day = 0`, `T_u` advanced by one
day) differ by exactly one turn of 86400 s, up to `6e-5 s`, for `|T_u| ≤ 10` (±1000 years). -/
theorem gmst1982_midnight_continuity (tu : ℚ) (h : |tu| ≤ 10) :
    |gmst0 (tu + 1 / 36525) - gmst0 tu - 86400 * r + 86400| < 6e-5 := by
  rw [abs_le] at h
  obtain ⟨h1, h2⟩ := h
  have hsq : tu ^ 2 ≤ 100 := by nlinarith
  unfold gmst0 r
  rw [abs_lt]
  constructor <;> nlinarith

/-- The defect of the former implementation, which evaluated the cubic at the instant
`T = T_u(0h) + UT_day/36525` and still added `86400 r · UT_day`: it exceeds the correct value by
`8640184.812866 · UT_day / 36525` plus the tiny `T²`, `T³` terms, i.e. about `236.555 s` per day. -/
theorem gmst1982_old_defect (tu f : ℚ) :
    (gmst0 (tu + f / 36525) + 86400 * r * f) - (gmst0 tu + 86400 * r * f)
      = 8640184.812866 * f / 36525 + 0.093104 * ((tu + f / 36525) ^ 2 - tu ^ 2)
        - 6.2e-6 * ((tu + f / 36525) ^ 3 - tu ^ 3) := by
  unfold gmst0; ring

end ParabolaFormal.SiderealTime
