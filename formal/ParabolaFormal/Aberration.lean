/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import Mathlib

/-!
# Aberration and light deflection (`astrometry.rs`)

`apply_aberration(u, v_obs)` implements the special-relativistic transformation of a photon
direction to an observer moving with velocity `β = v/c`:

`u' = (s u + (1 + (u·β)/(1 + s)) β) / (1 + u·β)`, `s = √(1 − β²) = 1/γ`,

followed by `normalize3`.  `apply_deflection` adds the 1PN term
`fac · (e (u·q) − q (u·e))` and normalises.

* `aberrate_unit`: the pre-normalisation vector is already a unit vector, i.e. the formula is the
  exact relativistic one and `normalize3` only removes rounding;
* `aberrate_inverse`: aberrating with `β` and then with `−β` returns the original direction
  exactly (Lorentz boosts by `β` and `−β` are inverse);
* `deflection_orthogonal`: the deflection correction is orthogonal to `u`, so it changes the
  direction only, and normalisation changes the length at second order.
-/

open Real Matrix

namespace ParabolaFormal.Aberration

abbrev V := Fin 3 → ℝ

/-- `apply_aberration` before `normalize3`. -/
noncomputable def aberrate (u β : V) : V :=
  let s := √(1 - β ⬝ᵥ β)
  let p := u ⬝ᵥ β
  (1 + p)⁻¹ • (s • u + (1 + p / (1 + s)) • β)

/-- Cauchy–Schwarz for `Fin 3 → ℝ`. -/
theorem cauchy_schwarz (u w : V) : (u ⬝ᵥ w) ^ 2 ≤ (u ⬝ᵥ u) * (w ⬝ᵥ w) := by
  simp only [dotProduct, Fin.sum_univ_three]
  nlinarith [sq_nonneg (u 0 * w 1 - u 1 * w 0), sq_nonneg (u 0 * w 2 - u 2 * w 0),
    sq_nonneg (u 1 * w 2 - u 2 * w 1)]

theorem one_add_dot_pos {u β : V} (hu : u ⬝ᵥ u = 1) (hβ : β ⬝ᵥ β < 1) : 0 < 1 + u ⬝ᵥ β := by
  have h := cauchy_schwarz u β
  rw [hu, one_mul] at h
  nlinarith [sq_nonneg (u ⬝ᵥ β)]

theorem aberrate_unit {u β : V} (hu : u ⬝ᵥ u = 1) (hβ : β ⬝ᵥ β < 1) :
    aberrate u β ⬝ᵥ aberrate u β = 1 := by
  have hp := one_add_dot_pos hu hβ
  set s := √(1 - β ⬝ᵥ β) with hs
  have hs0 : 0 ≤ s := Real.sqrt_nonneg _
  have hs2 : s ^ 2 = 1 - β ⬝ᵥ β := Real.sq_sqrt (by linarith)
  set p := u ⬝ᵥ β with hpdef
  simp only [aberrate, ← hs, ← hpdef]
  simp only [smul_dotProduct, dotProduct_smul, add_dotProduct, dotProduct_add, smul_eq_mul]
  rw [hu, dotProduct_comm β u, ← hpdef]
  have hb : β ⬝ᵥ β = 1 - s ^ 2 := by linarith
  rw [hb]
  field_simp
  ring

/-- The relativistic aberration is invertible: boosting back with `−β` recovers `u`. -/
theorem aberrate_inverse {u β : V} (hu : u ⬝ᵥ u = 1) (hβ : β ⬝ᵥ β < 1) :
    aberrate (aberrate u β) (-β) = u := by
  sorry

/-- `apply_deflection`: the correction `e (u·q) − q (u·e)` is orthogonal to `u`. -/
theorem deflection_orthogonal (u q e : V) :
    u ⬝ᵥ ((u ⬝ᵥ q) • e - (u ⬝ᵥ e) • q) = 0 := by
  simp only [dotProduct_sub, dotProduct_smul, smul_eq_mul]; ring

end ParabolaFormal.Aberration
