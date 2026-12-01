/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import Mathlib

/-!
# Smooth blending (`moseph.rs::smooth5`, `blend_zone_pair`; `time.rs::eval_smh2016_spline`)

The analytical ephemeris is fitted in five overlapping epoch zones and cross-faded with the
quintic smoothstep `s(x) = x³(x(6x − 15) + 10)`; the ΔT model fades its 2016 spline endpoint into
the long-term parabola with the cubic smoothstep `w(x) = x²(3 − 2x)`.

* `smooth5_jets`: `s(0) = 0`, `s(1) = 1`, `s′(0) = s′(1) = 0`, `s″(0) = s″(1) = 0`;
* `smooth5_mono`, `smooth5_range`: `s` is increasing and maps `[0, 1]` onto `[0, 1]`, so the
  blend is a convex combination of the two zone solutions (the `clamp(0, 1)` is inactive inside
  the blend window);
* `blend_matches_C2`: the blended position `A(t)(1 − w(t)) + B(t) w(t)`, `w(t) = s((t − lo)/(hi − lo))`,
  agrees with zone `A` to second order at `lo` and with zone `B` to second order at `hi`
  (value, velocity and acceleration), so the stitched ephemeris is `C²` across every zone
  boundary: no jump in position, velocity or acceleration;
* `smooth3_jets`: the ΔT cross-fade is `C¹` (`w″(0) = 6 ≠ 0`), i.e. continuous in ΔT and its
  rate but not in the second derivative.
-/

open Real

namespace ParabolaFormal.Blend

/-- `smooth5` on `[0, 1]` (the Rust clamps the argument first). -/
def smooth5 (x : ℝ) : ℝ := x * x * x * (x * (6 * x - 15) + 10)
def smooth5' (x : ℝ) : ℝ := 30 * x ^ 2 * (x - 1) ^ 2
def smooth5'' (x : ℝ) : ℝ := 60 * x * (x - 1) * (2 * x - 1)

theorem hasDerivAt_smooth5 (x : ℝ) : HasDerivAt smooth5 (smooth5' x) x := by
  have h : HasDerivAt (fun x : ℝ => 6 * x ^ 5 - 15 * x ^ 4 + 10 * x ^ 3)
      (6 * (5 * x ^ 4) - 15 * (4 * x ^ 3) + 10 * (3 * x ^ 2)) x := by
    have h5 := (hasDerivAt_pow 5 x).const_mul (6 : ℝ)
    have h4 := (hasDerivAt_pow 4 x).const_mul (15 : ℝ)
    have h3 := (hasDerivAt_pow 3 x).const_mul (10 : ℝ)
    convert (h5.sub h4).add h3 using 1
  have e : smooth5 = fun x : ℝ => 6 * x ^ 5 - 15 * x ^ 4 + 10 * x ^ 3 := by
    funext y; simp [smooth5]; ring
  rw [e]
  convert h using 1
  simp [smooth5']; ring

theorem hasDerivAt_smooth5' (x : ℝ) : HasDerivAt smooth5' (smooth5'' x) x := by
  have e : smooth5' = fun x : ℝ => 30 * x ^ 4 - 60 * x ^ 3 + 30 * x ^ 2 := by
    funext y; simp [smooth5']; ring
  rw [e]
  have h4 := (hasDerivAt_pow 4 x).const_mul (30 : ℝ)
  have h3 := (hasDerivAt_pow 3 x).const_mul (60 : ℝ)
  have h2 := (hasDerivAt_pow 2 x).const_mul (30 : ℝ)
  convert (h4.sub h3).add h2 using 1
  simp [smooth5'']; ring

theorem smooth5_jets :
    smooth5 0 = 0 ∧ smooth5 1 = 1 ∧ smooth5' 0 = 0 ∧ smooth5' 1 = 0 ∧
      smooth5'' 0 = 0 ∧ smooth5'' 1 = 0 := by
  norm_num [smooth5, smooth5', smooth5'']

theorem smooth5_mono : MonotoneOn smooth5 (Set.Icc 0 1) := by
  apply monotoneOn_of_deriv_nonneg (convex_Icc 0 1)
  · exact (fun x _ => (hasDerivAt_smooth5 x).continuousAt.continuousWithinAt)
  · exact fun x _ => (hasDerivAt_smooth5 x).differentiableAt.differentiableWithinAt
  · intro x _
    rw [(hasDerivAt_smooth5 x).deriv]
    unfold smooth5'; positivity

theorem smooth5_range {x : ℝ} (h0 : 0 ≤ x) (h1 : x ≤ 1) : 0 ≤ smooth5 x ∧ smooth5 x ≤ 1 := by
  have hm := smooth5_mono
  have a := hm ⟨le_refl 0, zero_le_one⟩ ⟨h0, h1⟩ h0
  have b := hm ⟨h0, h1⟩ ⟨zero_le_one, le_refl 1⟩ h1
  simp [smooth5_jets.1, smooth5_jets.2.1] at a b
  exact ⟨a, b⟩

/-! ## The blended trajectory is `C²` across the window ends -/

/-- `blend_zone_pair` for one coordinate: `A(t)(1 − w) + B(t) w`. -/
noncomputable def blend (A B : ℝ → ℝ) (lo hi t : ℝ) : ℝ :=
  A t * (1 - smooth5 ((t - lo) / (hi - lo))) + B t * smooth5 ((t - lo) / (hi - lo))

/-- Velocity of the blend (product and chain rule). -/
noncomputable def blend' (A B A' B' : ℝ → ℝ) (lo hi t : ℝ) : ℝ :=
  let x := (t - lo) / (hi - lo)
  A' t * (1 - smooth5 x) + B' t * smooth5 x + (B t - A t) * (smooth5' x / (hi - lo))

theorem blend_hasDerivAt (A B A' B' : ℝ → ℝ) (lo hi t : ℝ)
    (hA : HasDerivAt A (A' t) t) (hB : HasDerivAt B (B' t) t) :
    HasDerivAt (blend A B lo hi) (blend' A B A' B' lo hi t) t := by
  have hx : HasDerivAt (fun τ => (τ - lo) / (hi - lo)) (1 / (hi - lo)) t := by
    simpa using ((hasDerivAt_id t).sub_const lo).div_const (hi - lo)
  have hs := (hasDerivAt_smooth5 ((t - lo) / (hi - lo))).comp t hx
  have := (hA.mul ((hasDerivAt_const t (1 : ℝ)).sub hs)).add (hB.mul hs)
  unfold blend blend'
  convert this using 1
  · funext s
    simp only [Function.comp, Pi.mul_apply, Pi.sub_apply, Pi.add_apply] <;> ring_nf
  · simp only [Function.comp, Pi.mul_apply, Pi.sub_apply, Pi.add_apply] <;> ring_nf

/-- At the window ends the blend has the value and velocity of the zone it hands over from / to. -/
theorem blend_matches_C1 (A B A' B' : ℝ → ℝ) (lo hi : ℝ) (hlh : lo < hi) :
    blend A B lo hi lo = A lo ∧ blend A B lo hi hi = B hi ∧
      blend' A B A' B' lo hi lo = A' lo ∧ blend' A B A' B' lo hi hi = B' hi := by
  have hne : hi - lo ≠ 0 := by linarith
  have h0 : (lo - lo) / (hi - lo) = 0 := by simp
  have h1 : (hi - lo) / (hi - lo) = 1 := div_self hne
  obtain ⟨s0, s1, d0, d1, _, _⟩ := smooth5_jets
  refine ⟨?_, ?_, ?_, ?_⟩ <;> simp [blend, blend', h0, h1, s0, s1, d0, d1]

/-- Second order: the accelerations also match (the `s″` terms vanish at both ends). -/
theorem blend'_hasDerivAt (A B A' B' A'' B'' : ℝ → ℝ) (lo hi t : ℝ) (hlh : lo < hi)
    (hA : ∀ t, HasDerivAt A (A' t) t) (hB : ∀ t, HasDerivAt B (B' t) t)
    (hA' : ∀ t, HasDerivAt A' (A'' t) t) (hB' : ∀ t, HasDerivAt B' (B'' t) t) :
    HasDerivAt (blend' A B A' B' lo hi)
      (A'' t * (1 - smooth5 ((t - lo) / (hi - lo)))
        + B'' t * smooth5 ((t - lo) / (hi - lo))
        + 2 * (B' t - A' t) * (smooth5' ((t - lo) / (hi - lo)) / (hi - lo))
        + (B t - A t) * (smooth5'' ((t - lo) / (hi - lo)) / (hi - lo) ^ 2)) t := by
  have hne : hi - lo ≠ 0 := by linarith
  have hx : HasDerivAt (fun τ => (τ - lo) / (hi - lo)) (1 / (hi - lo)) t := by
    simpa using ((hasDerivAt_id t).sub_const lo).div_const (hi - lo)
  have hs := (hasDerivAt_smooth5 ((t - lo) / (hi - lo))).comp t hx
  have hs' := (hasDerivAt_smooth5' ((t - lo) / (hi - lo))).comp t hx
  have h1 := (hA' t).mul ((hasDerivAt_const t (1 : ℝ)).sub hs)
  have h2 := (hB' t).mul hs
  have h3 := ((hB t).sub (hA t)).mul (hs'.div_const (hi - lo))
  have hsum := (h1.add h2).add h3
  unfold blend'
  convert hsum using 1
  · funext s
    simp only [Function.comp, Pi.mul_apply, Pi.sub_apply, Pi.add_apply] <;> ring_nf
  · simp only [Function.comp, Pi.mul_apply, Pi.sub_apply, Pi.add_apply]
    field_simp
    ring

/-- Second order: the accelerations also match (the `s″` terms vanish at both ends). -/
theorem blend_matches_C2 (A B A' B' A'' B'' : ℝ → ℝ) (lo hi : ℝ) (hlh : lo < hi)
    (hA : ∀ t, HasDerivAt A (A' t) t) (hB : ∀ t, HasDerivAt B (B' t) t)
    (hA' : ∀ t, HasDerivAt A' (A'' t) t) (hB' : ∀ t, HasDerivAt B' (B'' t) t) :
    HasDerivAt (blend' A B A' B' lo hi) (A'' lo) lo ∧
      HasDerivAt (blend' A B A' B' lo hi) (B'' hi) hi := by
  have h0 : (lo - lo) / (hi - lo) = 0 := by simp
  have h1 : (hi - lo) / (hi - lo) = 1 := div_self (by linarith)
  obtain ⟨s0, s1, d0, d1, e0, e1⟩ := smooth5_jets
  constructor
  · have := blend'_hasDerivAt A B A' B' A'' B'' lo hi lo hlh hA hB hA' hB'
    convert this using 1 <;> simp [h0, s0, d0, e0]
  · have := blend'_hasDerivAt A B A' B' A'' B'' lo hi hi hlh hA hB hA' hB'
    convert this using 1 <;> simp [h1, s1, d1, e1]

/-! ## The ΔT cross-fade -/

def smooth3 (x : ℝ) : ℝ := x * x * (3 - 2 * x)

theorem hasDerivAt_smooth3 (x : ℝ) : HasDerivAt smooth3 (6 * x - 6 * x ^ 2) x := by
  have e : smooth3 = fun x : ℝ => 3 * x ^ 2 - 2 * x ^ 3 := by
    funext y; simp [smooth3]; ring
  rw [e]
  have h : HasDerivAt (fun x : ℝ => 3 * x ^ 2 - 2 * x ^ 3)
      (3 * (2 * x) - 2 * (3 * x ^ 2)) x := by
    have h2 := (hasDerivAt_pow 2 x).const_mul (3 : ℝ)
    have h3 := (hasDerivAt_pow 3 x).const_mul (2 : ℝ)
    convert h2.sub h3 using 1 <;> ring
  convert h using 1
  ring

theorem smooth3_jets :
    smooth3 0 = 0 ∧ smooth3 1 = 1 ∧
      HasDerivAt smooth3 0 0 ∧ HasDerivAt smooth3 0 1 ∧
        HasDerivAt (fun x : ℝ => 6 * x - 6 * x ^ 2) 6 0 := by
  refine ⟨by norm_num [smooth3], by norm_num [smooth3], ?_, ?_, ?_⟩
  · simpa using hasDerivAt_smooth3 0
  · simpa using hasDerivAt_smooth3 1
  · have h : HasDerivAt (fun x : ℝ => 6 * x - 6 * x ^ 2) (6 - 6 * (2 * 0)) 0 := by
      have h1 := (hasDerivAt_id (0 : ℝ)).const_mul (6 : ℝ)
      have h2 := (hasDerivAt_pow 2 (0 : ℝ)).const_mul (6 : ℝ)
      convert h1.sub h2 using 1
      · funext s; simp only [Pi.sub_apply, id_eq]
      · ring
    simpa using h

end ParabolaFormal.Blend
