import Mathlib

example (p s : ℝ) (hp : 1 + p ≠ 0) :
    s ^ 2 * (1 + p)⁻¹ = 1 + s ^ 2 * (1 + p)⁻¹ - p * (1 + p)⁻¹ - (1 + p)⁻¹ := by
  field_simp
  ring
