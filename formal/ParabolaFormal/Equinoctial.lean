/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import Mathlib

/-!
# Equinoctial elements (`moseph.rs::equinoctial_to_pos`)

The analytical ephemeris converts equinoctial elements `(a, λ, k, h, q, p)` to a position by

* solving the generalised Kepler equation `F + h cos F − k sin F = λ` by Newton's method,
* forming the in-plane coordinates
  `X = a((1 − h²β) cos F + hkβ sin F − k)`, `Y = a((1 − k²β) sin F + hkβ cos F − h)` with
  `β = 1/(1 + √(1 − k² − h²))`,
* and mapping them with the orbital-plane basis `f, g` built from `(p, q)`.

Results (for `k² + h² < 1`, i.e. elliptic orbits):

* `kepler_strictMono` / `kepler_unique`: the generalised Kepler equation has exactly one solution
  for every `λ`, and the Newton denominator `1 − h sin F − k cos F` never vanishes
  (`newton_denominator_pos`), so the iteration is well defined;
* `fg_orthonormal`: `f, g` are orthonormal for **every** `(p, q)`;
* `radius_formula`: `X² + Y² = a²(1 − k cos F − h sin F)²`, the orbital radius.
-/

open Real Matrix

namespace ParabolaFormal.Equinoctial

noncomputable def kepler (h k : ℝ) (F : ℝ) : ℝ := F + h * cos F - k * sin F

theorem abs_hs_kc_lt {h k : ℝ} (he : k ^ 2 + h ^ 2 < 1) (F : ℝ) : |h * sin F + k * cos F| < 1 := by
  have hcs := sin_sq_add_cos_sq F
  have hsq : (h * sin F + k * cos F) ^ 2 ≤ (h ^ 2 + k ^ 2) * (sin F ^ 2 + cos F ^ 2) := by
    nlinarith [sq_nonneg (h * cos F - k * sin F)]
  rw [hcs, mul_one] at hsq
  have : (h * sin F + k * cos F) ^ 2 < 1 ^ 2 := by linarith
  exact abs_lt_of_sq_lt_sq this zero_le_one

theorem newton_denominator_pos {h k : ℝ} (he : k ^ 2 + h ^ 2 < 1) (F : ℝ) :
    0 < 1 - h * sin F - k * cos F := by
  have := abs_hs_kc_lt he F
  have := le_abs_self (h * sin F + k * cos F)
  linarith

theorem kepler_hasDerivAt (h k F : ℝ) :
    HasDerivAt (kepler h k) (1 - h * sin F - k * cos F) F := by
  have := ((hasDerivAt_id F).add ((hasDerivAt_cos F).const_mul h)).sub
    ((hasDerivAt_sin F).const_mul k)
  convert this using 1
  · funext s; simp [kepler]
  · ring

theorem kepler_strictMono {h k : ℝ} (he : k ^ 2 + h ^ 2 < 1) : StrictMono (kepler h k) := by
  apply strictMono_of_deriv_pos
  intro F
  rw [(kepler_hasDerivAt h k F).deriv]
  exact newton_denominator_pos he F

/-- Existence and uniqueness of the eccentric longitude for every mean longitude. -/
theorem kepler_unique {h k : ℝ} (he : k ^ 2 + h ^ 2 < 1) (lam : ℝ) :
    ∃! F, kepler h k F = lam := by
  have hcont : Continuous (kepler h k) := by unfold kepler; fun_prop
  -- `|kepler F − F| ≤ |h| + |k|`, so the function is surjective (intermediate value theorem)
  have hb : ∀ F, |kepler h k F - F| ≤ |h| + |k| := by
    intro F
    unfold kepler
    have e1 : |h * cos F| ≤ |h| := by
      rw [abs_mul]; exact mul_le_of_le_one_right (abs_nonneg h) (abs_cos_le_one F)
    have e2 : |k * sin F| ≤ |k| := by
      rw [abs_mul]; exact mul_le_of_le_one_right (abs_nonneg k) (abs_sin_le_one F)
    calc |F + h * cos F - k * sin F - F| = |h * cos F - k * sin F| := by ring_nf
      _ ≤ |h * cos F| + |k * sin F| := abs_sub _ _
      _ ≤ |h| + |k| := add_le_add e1 e2
  obtain ⟨F, hF⟩ : ∃ F, kepler h k F = lam := by
    have hlo : kepler h k (lam - (|h| + |k|)) ≤ lam := by
      have := hb (lam - (|h| + |k|)); rw [abs_le] at this; linarith
    have hhi : lam ≤ kepler h k (lam + (|h| + |k|)) := by
      have := hb (lam + (|h| + |k|)); rw [abs_le] at this; linarith
    have hle : lam - (|h| + |k|) ≤ lam + (|h| + |k|) := by
      have := abs_nonneg h; have := abs_nonneg k; linarith
    obtain ⟨F, _, hF⟩ := intermediate_value_Icc hle hcont.continuousOn ⟨hlo, hhi⟩
    exact ⟨F, hF⟩
  exact ⟨F, hF, fun G hG => (kepler_strictMono he).injective (hG.trans hF.symm)⟩

/-! ## Orbital-plane basis -/

noncomputable def fvec (p q : ℝ) : Fin 3 → ℝ :=
  ![(1 - p ^ 2 + q ^ 2) / (1 + p ^ 2 + q ^ 2), 2 * p * q / (1 + p ^ 2 + q ^ 2),
    -2 * p / (1 + p ^ 2 + q ^ 2)]

noncomputable def gvec (p q : ℝ) : Fin 3 → ℝ :=
  ![2 * p * q / (1 + p ^ 2 + q ^ 2), (1 + p ^ 2 - q ^ 2) / (1 + p ^ 2 + q ^ 2),
    2 * q / (1 + p ^ 2 + q ^ 2)]

theorem fg_orthonormal (p q : ℝ) :
    fvec p q ⬝ᵥ fvec p q = 1 ∧ gvec p q ⬝ᵥ gvec p q = 1 ∧ fvec p q ⬝ᵥ gvec p q = 0 := by
  have hd : (1 + p ^ 2 + q ^ 2) ≠ 0 := by positivity
  refine ⟨?_, ?_, ?_⟩ <;>
  · simp [fvec, gvec, dotProduct, Fin.sum_univ_three]
    field_simp
    ring

/-! ## Radius -/

noncomputable def betaOf (k h : ℝ) : ℝ := 1 / (1 + √(1 - (k ^ 2 + h ^ 2)))

noncomputable def inPlane (a k h F : ℝ) : ℝ × ℝ :=
  let β := betaOf k h
  (a * ((1 - h * h * β) * cos F + h * k * β * sin F - k),
    a * ((1 - k * k * β) * sin F + h * k * β * cos F - h))

theorem beta_relation {k h : ℝ} (he : k ^ 2 + h ^ 2 < 1) :
    (k ^ 2 + h ^ 2) * betaOf k h ^ 2 = 2 * betaOf k h - 1 := by
  have hs := Real.sq_sqrt (show 0 ≤ 1 - (k ^ 2 + h ^ 2) by linarith)
  have hpos : 0 < 1 + √(1 - (k ^ 2 + h ^ 2)) := by positivity
  unfold betaOf
  field_simp
  nlinarith [hs]

theorem radius_formula {a k h : ℝ} (he : k ^ 2 + h ^ 2 < 1) (F : ℝ) :
    (inPlane a k h F).1 ^ 2 + (inPlane a k h F).2 ^ 2 = (a * (1 - k * cos F - h * sin F)) ^ 2 := by
  have hb := beta_relation he
  have hcs := sin_sq_add_cos_sq F
  simp only [inPlane]
  set β := betaOf k h
  linear_combination a ^ 2 * (h * cos F - k * sin F) ^ 2 * hb
    + a ^ 2 * (1 - (k ^ 2 + h ^ 2)) * hcs

end ParabolaFormal.Equinoctial
