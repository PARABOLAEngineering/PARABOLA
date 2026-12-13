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
  set s := √(1 - β ⬝ᵥ β) with hs
  have hs2 : s ^ 2 = 1 - β ⬝ᵥ β := Real.sq_sqrt (by linarith)
  have hspos : 0 < s := Real.sqrt_pos.mpr (by linarith)
  have hspos1 : 0 < 1 + s := by positivity
  set p := u ⬝ᵥ β with hpdef
  have hp : 0 < 1 + p := one_add_dot_pos hu hβ
  have hb : β ⬝ᵥ β = 1 - s ^ 2 := by linarith
  have hAB : aberrate u β = (1 + p)⁻¹ • (s • u + (1 + p / (1 + s)) • β) := by
    simp only [aberrate, ← hs, ← hpdef]
  have hdot : aberrate u β ⬝ᵥ β = (1 + p - s ^ 2) / (1 + p) := by
    rw [hAB]
    simp only [smul_dotProduct, add_dotProduct, smul_eq_mul, ← hpdef, hb]
    field_simp
    ring
  have hq : aberrate u β ⬝ᵥ (-β) = -((1 + p - s ^ 2) / (1 + p)) := by
    rw [dotProduct_neg, hdot]
  have h1q : 1 + (-((1 + p - s ^ 2) / (1 + p))) = s ^ 2 / (1 + p) := by
    field_simp
    ring
  have h1qne : (1 + (-((1 + p - s ^ 2) / (1 + p)))) ≠ 0 := by
    rw [h1q]
    exact ne_of_gt (div_pos (pow_pos hspos 2) hp)
  have hinner : s • ((1 + p)⁻¹ • (s • u + (1 + p / (1 + s)) • β))
      + (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s)) • (-β)
      = (1 + (-((1 + p - s ^ 2) / (1 + p)))) • u := by
    have hcoef : s * (1 + p)⁻¹ * s = 1 + (-((1 + p - s ^ 2) / (1 + p))) := by
      field_simp
      ring
    have hcoef2 : s * (1 + p)⁻¹ * (1 + p / (1 + s))
        - (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s)) = 0 := by
      field_simp
      ring
    have hbeta : ((s * (1 + p)⁻¹) * (1 + p / (1 + s))) • β
        + (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s)) • (-β)
        = (((s * (1 + p)⁻¹) * (1 + p / (1 + s)))
            - (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s))) • β := by
      rw [smul_neg, ← sub_eq_add_neg, ← sub_smul]
    calc
      s • ((1 + p)⁻¹ • (s • u + (1 + p / (1 + s)) • β))
          + (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s)) • (-β)
        = (s * (1 + p)⁻¹) • (s • u + (1 + p / (1 + s)) • β)
            + (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s)) • (-β) := by
            rw [smul_smul]
      _ = ((s * (1 + p)⁻¹) • (s • u) + (s * (1 + p)⁻¹) • ((1 + p / (1 + s)) • β))
            + (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s)) • (-β) := by
            rw [smul_add]
      _ = ((s * (1 + p)⁻¹) * s) • u + ((s * (1 + p)⁻¹) * (1 + p / (1 + s))) • β
            + (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s)) • (-β) := by
            rw [smul_smul, smul_smul]
      _ = ((s * (1 + p)⁻¹) * s) • u
            + (((s * (1 + p)⁻¹) * (1 + p / (1 + s))) • β
              + (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s)) • (-β)) := by
            rw [add_assoc]
      _ = ((s * (1 + p)⁻¹) * s) • u
            + ((((s * (1 + p)⁻¹) * (1 + p / (1 + s)))
              - (1 + (-((1 + p - s ^ 2) / (1 + p))) / (1 + s))) • β) := by
            rw [hbeta]
      _ = (1 + (-((1 + p - s ^ 2) / (1 + p)))) • u := by
            rw [hcoef, hcoef2, zero_smul, add_zero]
  have houter : aberrate (aberrate u β) (-β)
      = (1 + (aberrate u β ⬝ᵥ (-β)))⁻¹ •
          (√(1 - (-β) ⬝ᵥ (-β)) • aberrate u β
            + (1 + (aberrate u β ⬝ᵥ (-β)) / (1 + √(1 - (-β) ⬝ᵥ (-β)))) • (-β)) := rfl
  rw [houter, hq, show √(1 - (-β) ⬝ᵥ (-β)) = s from by
    simp only [neg_dotProduct, dotProduct_neg, neg_neg]
    exact hs.symm, hAB, hinner, smul_smul, inv_mul_cancel₀ h1qne, one_smul]

/-- `apply_deflection`: the correction `e (u·q) − q (u·e)` is orthogonal to `u`. -/
theorem deflection_orthogonal (u q e : V) :
    u ⬝ᵥ ((u ⬝ᵥ q) • e - (u ⬝ᵥ e) • q) = 0 := by
  simp only [dotProduct_sub, dotProduct_smul, smul_eq_mul]; ring

end ParabolaFormal.Aberration
