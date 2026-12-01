/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import Mathlib

/-!
# Chebyshev series evaluation (`simd_cheb.rs`, `moseph.rs`)

Every DE441 position the core returns is a Chebyshev series evaluated by
`simd_cheb.rs::eval_cheb_scalar` / `eval_cheb_pos_vel` (and their SIMD/FMA lane twins, which run
the identical recurrence), and the analytical fallback ephemeris `moseph.rs` evaluates its
element polynomials with `eval_cheb`.

* `clenshaw_eq_sum`: the Clenshaw backward recurrence of `eval_cheb_scalar`
  (`b_k = 2x b_{k+1} − b_{k+2} + c_k`, result `x b_1 − b_2 + c_0`) equals `Σ c_k T_k(x)` exactly;
* `clenshaw_hasDerivAt`: the derivative recurrence of `eval_dcheb_scalar` / `eval_cheb_pos_vel`
  (`v_k = 2x v_{k+1} − v_{k+2} + 2 b_{k+1}`, result `x v_1 + b_1 − v_2`) is the exact derivative
  of that series — so the ephemeris velocities are the true time derivatives of the positions
  (times the chain-rule factor `scale_vel = 2 / segment_length`, `velocity_chain_rule`);
* `forward_eq_sum`: the forward recurrence of `moseph.rs::eval_cheb` computes the same series;
* `chebT_cos`: the recurrence polynomials are the Chebyshev polynomials, `T_n(cos θ) = cos(nθ)`.

`mul_add` (FMA) is exact multiply-add in ℝ, so the AVX2/NEON kernels compute the same function.
-/

open Real

namespace ParabolaFormal.Chebyshev

/-- `T_n(x)` by the three-term recurrence (as unrolled in the Rust code). -/
noncomputable def chebT : ℕ → ℝ → ℝ
  | 0, _ => 1
  | 1, x => x
  | n + 2, x => 2 * x * chebT (n + 1) x - chebT n x

/-- Chebyshev polynomials of the second kind, `U_n(x)`. -/
noncomputable def chebU : ℕ → ℝ → ℝ
  | 0, _ => 1
  | 1, x => 2 * x
  | n + 2, x => 2 * x * chebU (n + 1) x - chebU n x

/-- `U_{n-1}` with `U_{-1} = 0`. -/
noncomputable def chebUprev : ℕ → ℝ → ℝ
  | 0, _ => 0
  | n + 1, x => chebU n x

theorem chebT_succ (n : ℕ) (x : ℝ) : chebT (n + 1) x = x * chebU n x - chebUprev n x := by
  induction n using Nat.strong_induction_on with
  | _ n ih =>
    match n, ih with
    | 0, _ => simp [chebT, chebU, chebUprev]
    | 1, _ => simp [chebT, chebU, chebUprev]; ring
    | n + 2, ih =>
      have h1 := ih (n + 1) (by omega)
      have h0 := ih n (by omega)
      rw [show n + 2 + 1 = (n + 1) + 2 by omega, chebT]
      rw [h1, h0]
      cases n with
      | zero => simp [chebT, chebU, chebUprev]; ring
      | succ m => simp only [chebU, chebUprev] at *; ring

/-- The recurrence polynomials are Mathlib's Chebyshev polynomials. -/
theorem chebT_eq_mathlib (n : ℕ) (x : ℝ) :
    chebT n x = (Polynomial.Chebyshev.T ℝ n).eval x := by
  induction n using Nat.strong_induction_on with
  | _ n ih =>
    match n, ih with
    | 0, _ => simp [chebT]
    | 1, _ => simp [chebT]
    | n + 2, ih =>
      rw [chebT, ih (n + 1) (by omega), ih n (by omega)]
      have := Polynomial.Chebyshev.T_add_two ℝ (n : ℤ)
      push_cast at this ⊢
      rw [this]; simp

/-- `T_n(cos θ) = cos(n θ)`. -/
theorem chebT_cos (n : ℕ) (θ : ℝ) : chebT n (cos θ) = cos (n * θ) := by
  rw [chebT_eq_mathlib]
  simpa using Polynomial.Chebyshev.T_real_cos θ n

/-! ## The series and the Clenshaw recurrence -/

/-- `Σ_k c_{i+k} T_{i+k}(x)` for a coefficient list starting at index `i`. -/
noncomputable def chebSum : List ℝ → ℕ → ℝ → ℝ
  | [], _, _ => 0
  | c :: cs, i, x => c * chebT i x + chebSum cs (i + 1) x

noncomputable def uSum : List ℝ → ℕ → ℝ → ℝ
  | [], _, _ => 0
  | c :: cs, i, x => c * chebU i x + uSum cs (i + 1) x

noncomputable def uPrevSum : List ℝ → ℕ → ℝ → ℝ
  | [], _, _ => 0
  | c :: cs, i, x => c * chebUprev i x + uPrevSum cs (i + 1) x

/-- One backward Clenshaw step: `(b1, b2) ↦ (2x b1 − b2 + c_k, b1)`. -/
noncomputable def step (x : ℝ) (ck : ℝ) (s : ℝ × ℝ) : ℝ × ℝ := (2 * x * s.1 - s.2 + ck, s.1)

/-- The loop `k = n−1 … 1` of `eval_cheb_scalar` over `cs = [c_1, …, c_{n−1}]`: returns `(b_1, b_2)`. -/
noncomputable def clenshawLoop (x : ℝ) (cs : List ℝ) : ℝ × ℝ := cs.foldr (step x) (0, 0)

/-- `eval_cheb_scalar` (with `half_c0 = false`; the `half_c0` variant just halves `c_0`). -/
noncomputable def clenshaw (x : ℝ) : List ℝ → ℝ
  | [] => 0
  | c0 :: cs => x * (clenshawLoop x cs).1 - (clenshawLoop x cs).2 + c0

theorem uSum_rec (cs : List ℝ) (i : ℕ) (x : ℝ) :
    uSum cs (i + 2) x = 2 * x * uSum cs (i + 1) x - uSum cs i x := by
  induction cs generalizing i with
  | nil => simp [uSum]
  | cons c cs ih => simp only [uSum, chebU, ih]; ring

theorem uPrevSum_succ (cs : List ℝ) (i : ℕ) (x : ℝ) :
    uPrevSum cs (i + 1) x = uSum cs i x := by
  induction cs generalizing i with
  | nil => simp [uPrevSum, uSum]
  | cons c cs ih => simp only [uPrevSum, uSum, chebUprev, ih]

theorem chebSum_succ (cs : List ℝ) (i : ℕ) (x : ℝ) :
    chebSum cs (i + 1) x = x * uSum cs i x - uPrevSum cs i x := by
  induction cs generalizing i with
  | nil => simp [chebSum, uSum, uPrevSum]
  | cons c cs ih => simp only [chebSum, uSum, uPrevSum, chebT_succ, ih]; ring

theorem clenshawLoop_eq (x : ℝ) (cs : List ℝ) :
    clenshawLoop x cs = (uSum cs 0 x, uSum cs.tail 0 x) := by
  induction cs with
  | nil => simp [clenshawLoop, uSum]
  | cons c cs ih =>
    simp only [clenshawLoop, List.foldr_cons] at *
    rw [ih, step]
    simp only [List.tail_cons, Prod.mk.injEq, and_true]
    -- uSum (c :: cs) 0 = c + uSum cs 1, and uSum cs 1 = 2x uSum cs 0 − uSum cs.tail 0
    cases cs with
    | nil => simp [uSum, chebU]
    | cons d ds =>
      simp only [uSum, chebU, List.tail_cons]
      have h := uSum_rec ds 0 x
      simp only [zero_add] at h
      rw [h]; ring

/-- **Clenshaw is exact**: `eval_cheb_scalar` computes `Σ c_k T_k(x)`. -/
theorem clenshaw_eq_sum (x : ℝ) (c : List ℝ) : clenshaw x c = chebSum c 0 x := by
  cases c with
  | nil => simp [clenshaw, chebSum]
  | cons c0 cs =>
    simp only [clenshaw, chebSum, clenshawLoop_eq, chebT, mul_one]
    rw [chebSum_succ]
    have : uPrevSum cs 0 x = uSum cs.tail 0 x := by
      cases cs with
      | nil => simp [uPrevSum, uSum]
      | cons d ds => simp only [uPrevSum, chebUprev, mul_zero, zero_add, List.tail_cons,
          uPrevSum_succ]
    rw [this]; ring

/-! ## The derivative recurrence -/

/-- One step of the joint value/derivative loop of `eval_cheb_pos_vel`:
`b = 2x b1 + c − b2`, `v = 2x v1 + 2 b1 − v2`. -/
noncomputable def dstep (x : ℝ) (ck : ℝ) (s : ℝ × ℝ × ℝ × ℝ) : ℝ × ℝ × ℝ × ℝ :=
  (2 * x * s.1 - s.2.1 + ck, s.1, 2 * x * s.2.2.1 + 2 * s.1 - s.2.2.2, s.2.2.1)

noncomputable def dLoop (x : ℝ) (cs : List ℝ) : ℝ × ℝ × ℝ × ℝ := cs.foldr (dstep x) (0, 0, 0, 0)

/-- `eval_dcheb_scalar`: `x v_1 + b_1 − v_2`. -/
noncomputable def clenshawDeriv (x : ℝ) : List ℝ → ℝ
  | [] => 0
  | _ :: cs => x * (dLoop x cs).2.2.1 + (dLoop x cs).1 - (dLoop x cs).2.2.2

theorem dLoop_fst (x : ℝ) (cs : List ℝ) :
    ((dLoop x cs).1, (dLoop x cs).2.1) = clenshawLoop x cs := by
  induction cs with
  | nil => simp [dLoop, clenshawLoop]
  | cons c cs ih =>
    simp only [dLoop, clenshawLoop, List.foldr_cons] at *
    rw [← ih]; simp [dstep, step]

/-- The `v` components are the derivatives of the `b` components. -/
theorem dLoop_hasDerivAt (cs : List ℝ) (x : ℝ) :
    HasDerivAt (fun y => (dLoop y cs).1) (dLoop x cs).2.2.1 x ∧
      HasDerivAt (fun y => (dLoop y cs).2.1) (dLoop x cs).2.2.2 x := by
  induction cs with
  | nil => simp only [dLoop, List.foldr_nil]; exact ⟨hasDerivAt_const _ _, hasDerivAt_const _ _⟩
  | cons c cs ih =>
    obtain ⟨h1, h2⟩ := ih
    simp only [dLoop, List.foldr_cons] at *
    refine ⟨?_, h1⟩
    simp only [dstep]
    have hx : HasDerivAt (fun y : ℝ => 2 * y) 2 x := by
      simpa using (hasDerivAt_id x).const_mul (2 : ℝ)
    have := ((hx.mul h1).sub h2).add_const c
    convert this using 1
    ring

/-- **The velocity recurrence is the exact derivative** of the Clenshaw value. -/
theorem clenshaw_hasDerivAt (c : List ℝ) (x : ℝ) :
    HasDerivAt (fun y => clenshaw y c) (clenshawDeriv x c) x := by
  cases c with
  | nil => simp [clenshaw, clenshawDeriv]; exact hasDerivAt_const _ _
  | cons c0 cs =>
    obtain ⟨h1, h2⟩ := dLoop_hasDerivAt cs x
    have hb1 : ∀ y, (clenshawLoop y cs).1 = (dLoop y cs).1 := fun y => by
      rw [← dLoop_fst]
    have hb2 : ∀ y, (clenshawLoop y cs).2 = (dLoop y cs).2.1 := fun y => by
      rw [← dLoop_fst]
    simp only [clenshaw, clenshawDeriv, hb1, hb2]
    have := (((hasDerivAt_id x).mul h1).sub h2).add_const c0
    convert this using 1
    · rfl
    · simp only [id_eq]; ring

/-- `eval_cheb_pos_vel`: with normalised time `x(t) = s·(t − t_mid)`, the returned
`d_dx * scale_vel` is the derivative with respect to `t`. -/
theorem velocity_chain_rule (c : List ℝ) (s tmid t : ℝ) :
    HasDerivAt (fun τ => clenshaw (s * (τ - tmid)) c)
      (clenshawDeriv (s * (t - tmid)) c * s) t := by
  have hin : HasDerivAt (fun τ : ℝ => s * (τ - tmid)) s t := by
    simpa using ((hasDerivAt_id t).sub_const tmid).const_mul s
  exact (clenshaw_hasDerivAt c (s * (t - tmid))).comp t hin

/-! ## The forward recurrence of `moseph.rs::eval_cheb` -/

/-- State `(sum, t0, t1)` after consuming the coefficients `k = 0 … i−1`, as in the Rust loop
(`t2 = 2u·t1 − t0` for `k ≥ 2`). -/
noncomputable def fwdLoop (u : ℝ) : List ℝ → ℕ → ℝ × ℝ × ℝ → ℝ × ℝ × ℝ
  | [], _, s => s
  | v :: vs, k, (sum, t0, t1) =>
    match k with
    | 0 => fwdLoop u vs 1 (sum + v * 1, t0, t1)
    | 1 => fwdLoop u vs 2 (sum + v * u, t0, t1)
    | _ + 2 =>
      let t2 := 2 * u * t1 - t0
      fwdLoop u vs (k + 1) (sum + v * t2, t1, t2)

/-- `eval_cheb(c, u)`. -/
noncomputable def forwardCheb (u : ℝ) (c : List ℝ) : ℝ := (fwdLoop u c 0 (0, 1, u)).1

theorem fwdLoop_spec (u : ℝ) (vs : List ℝ) (k : ℕ) (hk : 2 ≤ k) (sum : ℝ) :
    (fwdLoop u vs k (sum, chebT (k - 2) u, chebT (k - 1) u)).1 = sum + chebSum vs k u := by
  induction vs generalizing k sum with
  | nil => simp [fwdLoop, chebSum]
  | cons v vs ih =>
    obtain ⟨m, rfl⟩ : ∃ m, k = m + 2 := ⟨k - 2, by omega⟩
    simp only [fwdLoop]
    have hT : 2 * u * chebT (m + 2 - 1) u - chebT (m + 2 - 2) u = chebT (m + 2) u := by
      simp [chebT]
    rw [hT]
    have := ih (m + 2 + 1) (by omega) (sum + v * chebT (m + 2) u)
    simp only [show m + 2 + 1 - 2 = m + 1 from by omega,
      show m + 2 + 1 - 1 = m + 2 from by omega] at this
    simp only [show m + 2 - 1 = m + 1 from by omega, show m + 2 - 2 = m from by omega] at *
    rw [this, chebSum]; ring

/-- **`moseph.rs::eval_cheb` computes the same Chebyshev series.** -/
theorem forward_eq_sum (u : ℝ) (c : List ℝ) : forwardCheb u c = chebSum c 0 u := by
  match c with
  | [] => simp [forwardCheb, fwdLoop, chebSum]
  | [a] => simp [forwardCheb, fwdLoop, chebSum, chebT]
  | a :: b :: rest =>
    simp only [forwardCheb, fwdLoop]
    have := fwdLoop_spec u rest 2 le_rfl (0 + a * 1 + b * u)
    simp only [show (2 : ℕ) - 2 = 0 from rfl, show (2 : ℕ) - 1 = 1 from rfl, chebT] at this
    rw [this]
    simp [chebSum, chebT]; ring

end ParabolaFormal.Chebyshev
