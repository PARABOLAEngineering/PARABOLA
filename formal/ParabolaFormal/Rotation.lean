/-
Copyright (c) 2026 PARABOLA. Licensed under the Apache License, Version 2.0.
-/
import Mathlib

/-!
# Reference-frame rotations (`frames.rs`)

Rust: `rot_x`, `rot_y`, `rot_z`, `mat3_mul`, `mat3_transpose`, `frame_bias_matrix`,
`precession_j2000_to_date_matrix`, `nutation_matrix`, and the sidereal/ecliptic frame products
built from them (`sidereal_ecliptic_info`, `gcrs_to_mean_equator_matrix`).

The Rust matrices are row-major `[[f64; 3]; 3]`; the Lean matrices below have exactly the same
entries (`M i j` = Rust `m[i][j]`), and `Matrix.mul` / `Matrix.transpose` / `Matrix.mulVec` are
`mat3_mul` / `mat3_transpose` / `mat3_apply`.

Results:

* each elementary rotation is a proper rotation (orthogonal with determinant `+1`), composes
  additively about its axis, and is inverted by its transpose (= the rotation by `−angle`);
* consequently **every** frame matrix the core builds by multiplying them — frame bias, the
  IAU 1976/2000/2006 and Laskar precession matrices, the nutation matrix, and their products — is
  a proper rotation *for all values of the model angles*, so a coefficient error can never make a
  frame transformation stretch, shear or mirror a vector;
* the Vondrák (2011) precession matrix, which the Rust code assembles from two pole vectors by
  cross products rather than from Euler angles, is also a proper rotation whenever the poles are
  not parallel (`vondrak_frame_SO3`), and the ecliptic-pole construction from `(P, Q)` yields a
  unit vector (`vondrak_pecl_unit`).
-/

open Real Matrix

namespace ParabolaFormal.Rotation

/-- The 3-D proper rotation group `SO(3)`. -/
abbrev SO3 : Submonoid (Matrix (Fin 3) (Fin 3) ℝ) := Matrix.specialOrthogonalGroup (Fin 3) ℝ

/-- `rot_x(angle)`: passive right-handed frame rotation by `+angle` about +X. -/
noncomputable def rotX (a : ℝ) : Matrix (Fin 3) (Fin 3) ℝ :=
  !![1, 0, 0; 0, cos a, sin a; 0, -sin a, cos a]

/-- `rot_y(angle)`. -/
noncomputable def rotY (a : ℝ) : Matrix (Fin 3) (Fin 3) ℝ :=
  !![cos a, 0, -sin a; 0, 1, 0; sin a, 0, cos a]

/-- `rot_z(angle)`. -/
noncomputable def rotZ (a : ℝ) : Matrix (Fin 3) (Fin 3) ℝ :=
  !![cos a, sin a, 0; -sin a, cos a, 0; 0, 0, 1]

/-! ## Elementary rotations -/

theorem rotX_mul (a b : ℝ) : rotX a * rotX b = rotX (a + b) := by
  ext i j
  fin_cases i <;> fin_cases j <;>
    simp [rotX, Matrix.mul_apply, Fin.sum_univ_three, cos_add, sin_add] <;> ring

theorem rotY_mul (a b : ℝ) : rotY a * rotY b = rotY (a + b) := by
  ext i j
  fin_cases i <;> fin_cases j <;>
    simp [rotY, Matrix.mul_apply, Fin.sum_univ_three, cos_add, sin_add] <;> ring

theorem rotZ_mul (a b : ℝ) : rotZ a * rotZ b = rotZ (a + b) := by
  ext i j
  fin_cases i <;> fin_cases j <;>
    simp [rotZ, Matrix.mul_apply, Fin.sum_univ_three, cos_add, sin_add] <;> ring

theorem rotX_zero : rotX 0 = 1 := by
  ext i j; fin_cases i <;> fin_cases j <;> simp [rotX]

theorem rotY_zero : rotY 0 = 1 := by
  ext i j; fin_cases i <;> fin_cases j <;> simp [rotY]

theorem rotZ_zero : rotZ 0 = 1 := by
  ext i j; fin_cases i <;> fin_cases j <;> simp [rotZ]

/-- The transpose (`mat3_transpose`) of a rotation is the rotation by the opposite angle. -/
theorem rotX_transpose (a : ℝ) : (rotX a)ᵀ = rotX (-a) := by
  ext i j; fin_cases i <;> fin_cases j <;> simp [rotX]

theorem rotY_transpose (a : ℝ) : (rotY a)ᵀ = rotY (-a) := by
  ext i j; fin_cases i <;> fin_cases j <;> simp [rotY]

theorem rotZ_transpose (a : ℝ) : (rotZ a)ᵀ = rotZ (-a) := by
  ext i j; fin_cases i <;> fin_cases j <;> simp [rotZ]

private theorem mem_SO3_of {M : Matrix (Fin 3) (Fin 3) ℝ} (h : M * Mᵀ = 1) (hd : M.det = 1) :
    M ∈ SO3 := by
  rw [Matrix.mem_specialOrthogonalGroup_iff]
  refine ⟨?_, hd⟩
  rw [Matrix.mem_orthogonalGroup_iff]
  exact h

theorem rotX_SO3 (a : ℝ) : rotX a ∈ SO3 := by
  refine mem_SO3_of ?_ ?_
  · rw [rotX_transpose, rotX_mul, add_neg_cancel, rotX_zero]
  · simp [rotX, Matrix.det_fin_three]; nlinarith [sin_sq_add_cos_sq a]

theorem rotY_SO3 (a : ℝ) : rotY a ∈ SO3 := by
  refine mem_SO3_of ?_ ?_
  · rw [rotY_transpose, rotY_mul, add_neg_cancel, rotY_zero]
  · simp [rotY, Matrix.det_fin_three]; nlinarith [sin_sq_add_cos_sq a]

theorem rotZ_SO3 (a : ℝ) : rotZ a ∈ SO3 := by
  refine mem_SO3_of ?_ ?_
  · rw [rotZ_transpose, rotZ_mul, add_neg_cancel, rotZ_zero]
  · simp [rotZ, Matrix.det_fin_three]; nlinarith [sin_sq_add_cos_sq a]

/-- A proper rotation preserves lengths: `‖M v‖² = ‖v‖²`. -/
theorem SO3_preserves_dot {M : Matrix (Fin 3) (Fin 3) ℝ} (hM : M ∈ SO3) (v w : Fin 3 → ℝ) :
    (M *ᵥ v) ⬝ᵥ (M *ᵥ w) = v ⬝ᵥ w := by
  rw [Matrix.mem_specialOrthogonalGroup_iff, Matrix.mem_orthogonalGroup_iff'] at hM
  have h1 : star M * M = 1 := hM.1
  have hs : star M = Mᵀ := by
    rw [Matrix.star_eq_conjTranspose]; exact Matrix.conjTranspose_eq_transpose_of_trivial M
  rw [hs] at h1
  calc (M *ᵥ v) ⬝ᵥ (M *ᵥ w)
      = ((M *ᵥ v) ᵥ* M) ⬝ᵥ w := by rw [Matrix.dotProduct_mulVec]
    _ = (v ᵥ* (Mᵀ * M)) ⬝ᵥ w := by rw [Matrix.vecMul_mulVec]
    _ = v ⬝ᵥ w := by rw [h1, Matrix.vecMul_one]

/-! ## The frame matrices of the core

The angle arguments are arbitrary reals: the theorems hold whatever the precession / nutation /
bias polynomials evaluate to.
-/

/-- `frame_bias_matrix`: `rot_x(−η₀) · rot_y(ξ₀) · rot_z(dα₀)`. -/
noncomputable def frameBias (dα ξ η : ℝ) : Matrix (Fin 3) (Fin 3) ℝ :=
  rotX (-η) * (rotY ξ * rotZ dα)

/-- IAU 1976 / 2000 / 2006 equatorial precession: `rot_z(−z_A) · rot_y(θ_A) · rot_z(−ζ_A)`. -/
noncomputable def precessionEuler (ζ z θ : ℝ) : Matrix (Fin 3) (Fin 3) ℝ :=
  rotZ (-z) * (rotY θ * rotZ (-ζ))

/-- Laskar (1986) precession: `rot_x(−ε_d) · rot_z(−w − p_A) · rot_x(i) · rot_z(w) · rot_x(ε₀)`. -/
noncomputable def precessionLaskar (εd w pA i ε0 : ℝ) : Matrix (Fin 3) (Fin 3) ℝ :=
  rotX (-εd) * (rotZ (-w - pA) * (rotX i * (rotZ w * rotX ε0)))

/-- `nutation_matrix`: `rot_x(−(ε + Δε)) · rot_z(−Δψ) · rot_x(ε)`. -/
noncomputable def nutation (ε Δψ Δε : ℝ) : Matrix (Fin 3) (Fin 3) ℝ :=
  rotX (-(ε + Δε)) * (rotZ (-Δψ) * rotX ε)

theorem frameBias_SO3 (dα ξ η : ℝ) : frameBias dα ξ η ∈ SO3 :=
  SO3.mul_mem (rotX_SO3 _) (SO3.mul_mem (rotY_SO3 _) (rotZ_SO3 _))

theorem precessionEuler_SO3 (ζ z θ : ℝ) : precessionEuler ζ z θ ∈ SO3 :=
  SO3.mul_mem (rotZ_SO3 _) (SO3.mul_mem (rotY_SO3 _) (rotZ_SO3 _))

theorem precessionLaskar_SO3 (εd w pA i ε0 : ℝ) : precessionLaskar εd w pA i ε0 ∈ SO3 :=
  SO3.mul_mem (rotX_SO3 _) (SO3.mul_mem (rotZ_SO3 _)
    (SO3.mul_mem (rotX_SO3 _) (SO3.mul_mem (rotZ_SO3 _) (rotX_SO3 _))))

theorem nutation_SO3 (ε Δψ Δε : ℝ) : nutation ε Δψ Δε ∈ SO3 :=
  SO3.mul_mem (rotX_SO3 _) (SO3.mul_mem (rotZ_SO3 _) (rotX_SO3 _))

/-- With zero nutation angles the nutation matrix is the identity (mean = true equator). -/
theorem nutation_zero (ε : ℝ) : nutation ε 0 0 = 1 := by
  rw [nutation, add_zero, neg_zero, rotZ_zero, one_mul, rotX_mul, neg_add_cancel, rotX_zero]

/-- With zero angles the precession matrix is the identity (J2000 frame at J2000). -/
theorem precessionEuler_zero : precessionEuler 0 0 0 = 1 := by
  simp [precessionEuler, rotZ_zero, rotY_zero]

/-- The GCRS → true-ecliptic-of-date chain used by `sidereal_ecliptic_info`,
`rot_x(ε_true) · N · P · B`, is a proper rotation. -/
theorem gcrs_to_ecliptic_SO3 (εt ε Δψ Δε ζ z θ dα ξ η : ℝ) :
    rotX εt * (nutation ε Δψ Δε * (precessionEuler ζ z θ * frameBias dα ξ η)) ∈ SO3 :=
  SO3.mul_mem (rotX_SO3 _) (SO3.mul_mem (nutation_SO3 _ _ _)
    (SO3.mul_mem (precessionEuler_SO3 _ _ _) (frameBias_SO3 _ _ _)))

/-! ## Vondrák (2011) precession from pole vectors

`precession_j2000_to_date_matrix` (default model) builds the matrix with rows
`x = normalize(p_equ × p_ecl)`, `y = normalize(p_equ × x)`, `z = p_equ`.
-/

/-- The rows-matrix `[x; y; z]`. -/
def rowsMatrix (x y z : Fin 3 → ℝ) : Matrix (Fin 3) (Fin 3) ℝ := Matrix.of ![x, y, z]

/-- `normalize3`. -/
noncomputable def normalize (v : Fin 3 → ℝ) : Fin 3 → ℝ := (√(v ⬝ᵥ v))⁻¹ • v

theorem normalize_dot_self {v : Fin 3 → ℝ} (hv : v ⬝ᵥ v ≠ 0) :
    normalize v ⬝ᵥ normalize v = 1 := by
  have hpos : 0 < v ⬝ᵥ v := lt_of_le_of_ne (dotProduct_self_star_nonneg v) (Ne.symm hv)
  simp only [normalize, smul_dotProduct, dotProduct_smul, smul_eq_mul]
  rw [← mul_assoc, ← mul_inv, ← sq, Real.sq_sqrt hpos.le, inv_mul_cancel₀ hv]

/-- The Vondrák frame is a proper rotation whenever `p_equ` is a unit vector not parallel to
`p_ecl`; in particular the second `normalize3` (of `p_equ × x`) does not change its argument. -/
theorem vondrak_frame_SO3 (pequ pecl : Fin 3 → ℝ) (hz : pequ ⬝ᵥ pequ = 1)
    (hpar : crossProduct pequ pecl ⬝ᵥ crossProduct pequ pecl ≠ 0) :
    let x := normalize (crossProduct pequ pecl)
    let y := normalize (crossProduct pequ x)
    y = crossProduct pequ x ∧ rowsMatrix x y pequ ∈ SO3 := by
  intro x y
  have hxx : x ⬝ᵥ x = 1 := normalize_dot_self hpar
  have hxz : pequ ⬝ᵥ x = 0 := by
    simp only [x, normalize, dotProduct_smul, dot_self_cross, smul_zero]
  -- |z × x|² = |z|²|x|² − (z·x)² = 1
  have hyy : crossProduct pequ x ⬝ᵥ crossProduct pequ x = 1 := by
    rw [cross_dot_cross, hz, hxx, hxz]; simp [dotProduct_comm]
  have hy : y = crossProduct pequ x := by
    simp only [y, normalize, hyy, Real.sqrt_one, inv_one, one_smul]
  refine ⟨hy, ?_⟩
  -- orthonormality of the rows
  have hxy : x ⬝ᵥ crossProduct pequ x = 0 := dot_cross_self pequ x
  have hzy : pequ ⬝ᵥ crossProduct pequ x = 0 := dot_self_cross pequ x
  have hMM : rowsMatrix x y pequ * (rowsMatrix x y pequ)ᵀ = 1 := by
    have hEq : rowsMatrix x y pequ * (rowsMatrix x y pequ)ᵀ =
        !![x ⬝ᵥ x, x ⬝ᵥ y, x ⬝ᵥ pequ;
           y ⬝ᵥ x, y ⬝ᵥ y, y ⬝ᵥ pequ;
           pequ ⬝ᵥ x, pequ ⬝ᵥ y, pequ ⬝ᵥ pequ] := by
      ext i j
      fin_cases i <;> fin_cases j <;>
        simp [rowsMatrix, Matrix.mul_apply, Matrix.transpose_apply, dotProduct, Fin.sum_univ_three]
    rw [hEq, hy]
    ext i j
    fin_cases i <;> fin_cases j <;>
      simp [hxx, hyy, hz, hxy, hzy, hxz, dotProduct_comm]
  have hdet : (rowsMatrix x y pequ).det = 1 := by
    have hyz : y ⨯₃ pequ = x := by
      rw [hy, cross_cross_eq_smul_sub_smul, hz]
      simp [hxz, dotProduct_comm]
    rw [show rowsMatrix x y pequ = ![x, y, pequ] from rfl, ← triple_product_eq_det, hyz, hxx]
  exact mem_SO3_of hMM hdet

/-- The ecliptic pole of `vondrak_ecliptic_and_equator_poles`,
`(P, −Q cos ε₀ − W sin ε₀, −Q sin ε₀ + W cos ε₀)` with `W = √(1 − P² − Q²)`, is a unit vector
(so the `normalize3` applied to it is the identity). -/
theorem vondrak_pecl_unit (P Q ε0 : ℝ) (h : P ^ 2 + Q ^ 2 ≤ 1) :
    let W := √(1 - P ^ 2 - Q ^ 2)
    P ^ 2 + (-Q * cos ε0 - W * sin ε0) ^ 2 + (-Q * sin ε0 + W * cos ε0) ^ 2 = 1 := by
  intro W
  have hW : W ^ 2 = 1 - P ^ 2 - Q ^ 2 := Real.sq_sqrt (by linarith)
  have hsc := sin_sq_add_cos_sq ε0
  nlinarith [hW, hsc]

end ParabolaFormal.Rotation
