/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import ParabolaFormal.Spherical

/-!
# Forward-mode dual numbers (`houses.rs::Dual`)

All house cusp and angle speeds (`cusp_speed`, `ascmc_speed`, deg/day) come from evaluating the
cusp formulas on dual numbers `(value, derivative)` seeded with the ARMC and obliquity rates.
This file proves that each `Dual` operation implements the corresponding differentiation rule, so
any formula composed from them returns the exact time derivative.

`Represents f t a` means `a.v = f t` and `a.d = f'(t)`.  For each operation `op` of `houses.rs`:
if the inputs represent `f` (and `g`) at `t`, the output represents `op ∘ f` at `t`.
The guards in the Rust code (`clamp`, `max(1e-30)`, `r2 > 1e-36`, `s > 1e-30`) are inactive under
the stated hypotheses, which are exactly the points where the function is differentiable.

`implicit_speed` justifies the Placidus/Gauquelin speed `−∂F/∂t / ∂F/∂λ` of `solve_placidus_cusp`.
-/

open Real

namespace ParabolaFormal.Dual

structure D where
  v : ℝ
  d : ℝ

def Represents (f : ℝ → ℝ) (t : ℝ) (a : D) : Prop := f t = a.v ∧ HasDerivAt f a.d t

def c (x : ℝ) : D := ⟨x, 0⟩
def add (a b : D) : D := ⟨a.v + b.v, a.d + b.d⟩
def sub (a b : D) : D := ⟨a.v - b.v, a.d - b.d⟩
def mul (a b : D) : D := ⟨a.v * b.v, a.v * b.d + a.d * b.v⟩
noncomputable def div (a b : D) : D := ⟨a.v / b.v, (a.d * b.v - a.v * b.d) / (b.v * b.v)⟩
def neg (a : D) : D := ⟨-a.v, -a.d⟩
noncomputable def sin (a : D) : D := ⟨Real.sin a.v, Real.cos a.v * a.d⟩
noncomputable def cos (a : D) : D := ⟨Real.cos a.v, -Real.sin a.v * a.d⟩
noncomputable def tan (a : D) : D := ⟨Real.tan a.v, (1 + Real.tan a.v * Real.tan a.v) * a.d⟩
/-- `Dual::asin`, with the Rust clamp and `max(1e-30)` guard. -/
noncomputable def asin (a : D) : D :=
  let cl := max (-1) (min a.v 1)
  ⟨Real.arcsin cl, a.d / √(max (1 - cl * cl) 1e-30)⟩
/-- `Dual::acos`, with the Rust clamp and `max(1e-30)` guard. -/
noncomputable def acos (a : D) : D :=
  let cl := max (-1) (min a.v 1)
  ⟨Real.arccos cl, -a.d / √(max (1 - cl * cl) 1e-30)⟩
noncomputable def atan (a : D) : D := ⟨Real.arctan a.v, a.d / (1 + a.v * a.v)⟩
/-- `Dual::atan2` (`self` = y), with the `r2 > 1e-36` guard. -/
noncomputable def atan2 (y x : D) : D :=
  let r2 := y.v * y.v + x.v * x.v
  ⟨Spherical.atan2 y.v x.v, if r2 > 1e-36 then (x.v * y.d - y.v * x.d) / r2 else 0⟩
/-- `Dual::sqrt`, with the `max(0)` and `s > 1e-30` guards. -/
noncomputable def sqrt (a : D) : D :=
  let s := √(max a.v 0)
  ⟨s, if s > 1e-30 then 0.5 * a.d / s else 0⟩

variable {f g : ℝ → ℝ} {t : ℝ} {a b : D}

theorem rep_const (x : ℝ) : Represents (fun _ => x) t (c x) := ⟨rfl, hasDerivAt_const t x⟩

theorem rep_id (seed : ℝ) : Represents (fun τ => τ * seed) t ⟨t * seed, seed⟩ :=
  ⟨rfl, by simpa using (hasDerivAt_id t).mul_const seed⟩

theorem rep_add (ha : Represents f t a) (hb : Represents g t b) :
    Represents (fun τ => f τ + g τ) t (add a b) :=
  ⟨by simp [add, ha.1, hb.1], ha.2.add hb.2⟩

theorem rep_sub (ha : Represents f t a) (hb : Represents g t b) :
    Represents (fun τ => f τ - g τ) t (sub a b) :=
  ⟨by simp [sub, ha.1, hb.1], ha.2.sub hb.2⟩

theorem rep_mul (ha : Represents f t a) (hb : Represents g t b) :
    Represents (fun τ => f τ * g τ) t (mul a b) := by
  refine ⟨by simp [mul, ha.1, hb.1], ?_⟩
  have := ha.2.mul hb.2
  rw [ha.1, hb.1] at this
  convert this using 1; simp only [mul]; ring

theorem rep_div (ha : Represents f t a) (hb : Represents g t b) (hb0 : b.v ≠ 0) :
    Represents (fun τ => f τ / g τ) t (div a b) := by
  refine ⟨by simp [div, ha.1, hb.1], ?_⟩
  have := ha.2.div hb.2 (by rw [hb.1]; exact hb0)
  rw [ha.1, hb.1] at this
  convert this using 1; simp only [div]; ring

theorem rep_neg (ha : Represents f t a) : Represents (fun τ => -f τ) t (neg a) :=
  ⟨by simp [neg, ha.1], ha.2.neg⟩

theorem rep_sin (ha : Represents f t a) : Represents (fun τ => Real.sin (f τ)) t (sin a) := by
  refine ⟨by simp [sin, ha.1], ?_⟩
  have := ha.2.sin; rw [ha.1] at this; simpa [sin] using this

theorem rep_cos (ha : Represents f t a) : Represents (fun τ => Real.cos (f τ)) t (cos a) := by
  refine ⟨by simp [cos, ha.1], ?_⟩
  have := ha.2.cos; rw [ha.1] at this; simpa [cos, neg_mul, mul_comm] using this

theorem rep_tan (ha : Represents f t a) (hc : Real.cos a.v ≠ 0) :
    Represents (fun τ => Real.tan (f τ)) t (tan a) := by
  refine ⟨by simp [tan, ha.1], ?_⟩
  have := (Real.hasDerivAt_tan (x := f t) (by rw [ha.1]; exact hc)).comp t ha.2
  rw [ha.1] at this
  refine this.congr_deriv ?_
  show 1 / Real.cos a.v ^ 2 * a.d = (1 + Real.tan a.v * Real.tan a.v) * a.d
  rw [Real.tan_eq_sin_div_cos]
  field_simp
  linear_combination -a.d * Real.sin_sq_add_cos_sq a.v

theorem rep_asin (ha : Represents f t a) (h : 1e-30 ≤ 1 - a.v * a.v) :
    Represents (fun τ => Real.arcsin (f τ)) t (asin a) := by
  have hlt : a.v * a.v < 1 := by linarith [show (0:ℝ) < 1e-30 by norm_num]
  have h1 : -1 < a.v := by nlinarith
  have h2 : a.v < 1 := by nlinarith
  have hcl : max (-1) (min a.v 1) = a.v := by
    rw [min_eq_left h2.le, max_eq_right h1.le]
  have hmax : max (1 - a.v * a.v) 1e-30 = 1 - a.v ^ 2 := by rw [max_eq_left h, sq]
  refine ⟨by simp only [asin, hcl, ha.1], ?_⟩
  have := (Real.hasDerivAt_arcsin (x := f t) (by rw [ha.1]; exact h1.ne') (by rw [ha.1]; exact h2.ne)).comp t ha.2
  rw [ha.1] at this
  refine this.congr_deriv ?_
  show _ = a.d / √(max (1 - max (-1) (min a.v 1) * max (-1) (min a.v 1)) 1e-30)
  rw [hcl, hmax]; ring

theorem rep_acos (ha : Represents f t a) (h : 1e-30 ≤ 1 - a.v * a.v) :
    Represents (fun τ => Real.arccos (f τ)) t (acos a) := by
  have hlt : a.v * a.v < 1 := by linarith [show (0:ℝ) < 1e-30 by norm_num]
  have h1 : -1 < a.v := by nlinarith
  have h2 : a.v < 1 := by nlinarith
  have hcl : max (-1) (min a.v 1) = a.v := by
    rw [min_eq_left h2.le, max_eq_right h1.le]
  have hmax : max (1 - a.v * a.v) 1e-30 = 1 - a.v ^ 2 := by rw [max_eq_left h, sq]
  refine ⟨by simp only [acos, hcl, ha.1], ?_⟩
  have := (Real.hasDerivAt_arccos (x := f t) (by rw [ha.1]; exact h1.ne') (by rw [ha.1]; exact h2.ne)).comp t ha.2
  rw [ha.1] at this
  refine this.congr_deriv ?_
  show _ = -a.d / √(max (1 - max (-1) (min a.v 1) * max (-1) (min a.v 1)) 1e-30)
  rw [hcl, hmax]; ring

theorem rep_atan (ha : Represents f t a) : Represents (fun τ => Real.arctan (f τ)) t (atan a) := by
  refine ⟨by simp [atan, ha.1], ?_⟩
  have := ha.2.arctan; rw [ha.1] at this; simpa [atan, sq, div_eq_mul_inv, mul_comm] using this

/-- `atan2` is differentiable off its branch cut (the negative real axis); there the Rust
derivative `(x dy − y dx)/(x² + y²)` is exact. -/
theorem rep_atan2 {fy fx : ℝ → ℝ} {y x : D} (hy : Represents fy t y) (hx : Represents fx t x)
    (hcut : 0 < x.v ∨ y.v ≠ 0) (hr : 1e-36 < y.v * y.v + x.v * x.v) :
    Represents (fun τ => Spherical.atan2 (fy τ) (fx τ)) t (atan2 y x) := by
  refine ⟨by simp [atan2, hy.1, hx.1], ?_⟩
  -- atan2 y x = Im (log (x + i y)), differentiable off the slit
  let z : ℝ → ℂ := fun τ => (fx τ : ℂ) + (fy τ : ℂ) * Complex.I
  have hz : HasDerivAt z ((x.d : ℂ) + (y.d : ℂ) * Complex.I) t :=
    hx.2.ofReal_comp.add (hy.2.ofReal_comp.mul_const Complex.I)
  have hzt : z t = ⟨x.v, y.v⟩ := by apply Complex.ext <;> simp [z, hx.1, hy.1]
  have hslit : z t ∈ Complex.slitPlane := by rw [hzt, Complex.mem_slitPlane_iff]; exact hcut
  have him := Complex.imCLM.hasFDerivAt.comp_hasDerivAt t (hz.clog_real hslit)
  have hfun : (fun τ => Spherical.atan2 (fy τ) (fx τ))
      = ⇑Complex.imCLM ∘ fun τ => Complex.log (z τ) := by
    funext τ
    simp only [Function.comp, Complex.imCLM_apply, Complex.log_im, Spherical.atan2]
    congr 1; apply Complex.ext <;> simp [z]
  rw [hfun]
  convert him using 1
  have hr0 : y.v * y.v + x.v * x.v ≠ 0 := by
    have : (0:ℝ) < 1e-36 := by norm_num
    linarith
  simp only [atan2, hr, ↓reduceIte, hzt, Complex.imCLM_apply, Complex.div_im, Complex.normSq_mk]
  simp
  field_simp
  ring

theorem rep_sqrt (ha : Represents f t a) (h : (1e-30 : ℝ) < √a.v) (hpos : 0 < a.v) :
    Represents (fun τ => √(f τ)) t (sqrt a) := by
  have hs : √(max a.v 0) = √a.v := by rw [max_eq_left hpos.le]
  refine ⟨by simp only [sqrt, hs, ha.1], ?_⟩
  have := ha.2.sqrt (by rw [ha.1]; exact hpos.ne')
  rw [ha.1] at this
  convert this using 1
  simp only [sqrt, hs, h, ↓reduceIte]; ring

/-- Implicit differentiation as in `solve_placidus_cusp`: if `F(λ(t), t) = 0` near `t₀` and `F`
is differentiable with partial derivatives `F_λ ≠ 0`, `F_t`, then `λ'(t₀) = −F_t / F_λ`. -/
theorem implicit_speed (F : ℝ × ℝ → ℝ) (lam : ℝ → ℝ) (t0 lam' Fl Ft : ℝ)
    (hF : HasFDerivAt F (Fl • ContinuousLinearMap.fst ℝ ℝ ℝ + Ft • ContinuousLinearMap.snd ℝ ℝ ℝ)
      (lam t0, t0))
    (hlam : HasDerivAt lam lam' t0) (hzero : ∀ τ, F (lam τ, τ) = 0) (hFl : Fl ≠ 0) :
    lam' = -Ft / Fl := by
  have hpath : HasDerivAt (fun τ => (lam τ, τ)) (lam', 1) t0 := hlam.prodMk (hasDerivAt_id t0)
  have hcomp := HasFDerivAt.comp_hasDerivAt (f := fun τ => (lam τ, τ)) t0 hF hpath
  have hconst : HasDerivAt (fun τ => F (lam τ, τ)) 0 t0 := by
    simp only [hzero]; exact hasDerivAt_const t0 0
  have huniq := hcomp.unique hconst
  simp at huniq
  field_simp
  linarith

end ParabolaFormal.Dual
